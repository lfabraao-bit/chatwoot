require 'rails_helper'

RSpec.describe Nexuszap::CommercialPlans do
  let(:account) { create(:account) }
  let(:admin) { create(:super_admin) }
  let(:addons) { described_class::ADDONS.index_with('0') }

  it 'leaves existing accounts unassigned and leaves their native limits intact' do
    expect(described_class.assignment(account)['plan']).to be_nil
    expect(described_class.effective_limits(described_class.assignment(account))).to be_nil
    expect(account.reload.internal_attributes).not_to have_key(described_class::ACCOUNT_KEY)
  end

  it 'assigns a plan with additional capacity and preserves other account metadata' do
    account.update!(internal_attributes: { 'existing_metadata' => 'preserved' })
    described_class.assign!(account, 'essential', addons.merge('users' => '2', 'storage_packs' => '2', 'social_packs' => '1'),
                            admin_id: admin.id)
    assignment = described_class.assignment(account.reload)
    expect(described_class.effective_limits(assignment)).to include('users' => 3, 'storage_gb' => 15, 'instagram' => 1, 'messenger' => 1)
    expect(account.internal_attributes['existing_metadata']).to eq('preserved')
    expect(assignment['history'].last).to include('admin_id' => admin.id)
    expect(described_class.catalog.fetch('essential')['integrations']).to be(false)
  end

  it 'rejects invalid quantities and social packs outside the essential plan' do
    expect do
      described_class.assign!(account, 'team', addons.merge('users' => '-1'), admin_id: admin.id)
    end.to raise_error(described_class::InvalidInput)
    expect do
      described_class.assign!(account, 'team', addons.merge('social_packs' => '1'), admin_id: admin.id)
    end.to raise_error(described_class::InvalidInput)
    expect(described_class.assignment(account.reload)['plan']).to be_nil
  end

  it 'persists catalog edits and updates assigned allowances' do
    described_class.assign!(account, 'professional', addons, admin_id: admin.id)
    limits = described_class.catalog.fetch('professional').fetch('limits').merge('users' => '4')
    described_class.update_plan!('professional', { name: 'Profissional', limits: limits, integrations: '0' }, admin_id: admin.id)
    expect(described_class.effective_limits(described_class.assignment(account.reload))).to include('users' => 4)
    expect(described_class.catalog.fetch('professional')['history'].size).to eq(1)
  end

  it 'measures registered users and customer inboxes even when no plan is assigned' do
    create(:account_user, account: account)
    create(:channel_email, account: account)
    expect(described_class.usage(account)).to include('users' => 1, 'email' => 1, 'whatsapp' => 0)
  end

  describe 'enforcement' do
    before { described_class.assign!(account, 'essential', addons, admin_id: admin.id) }

    it 'counts administrators and pending members, permits edits and allows another member after removal' do
      member = create(:account_user, account: account, role: :administrator)
      expect(account.reload.commercial_agent_limit(account.usage_limits[:agents])).to eq(1)
      expect { create(:account_user, account: account) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(member.update!(role: :agent)).to be(true)
      member.destroy!
      expect { create(:account_user, account: account) }.to change(account.account_users, :count).by(1)
    end

    it 'allows the included email inbox and blocks another without affecting an unrelated account' do
      create(:channel_email, account: account)
      expect { create(:channel_email, account: account) }.to raise_error(CustomExceptions::Inbox::LimitExceeded)
      expect(account.inboxes.where(channel_type: 'Channel::Email').count).to eq(1)
      other = create(:account)
      expect { create_list(:channel_email, 2, account: other) }.to change(other.inboxes, :count).by(2)
    end

    it 'uses the same WhatsApp quota for different providers' do
      create(:channel_whatsapp, account: account, provider: 'baileys', validate_provider_config: false, sync_templates: false)
      expect do
        create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', validate_provider_config: false, sync_templates: false)
      end.to raise_error(CustomExceptions::Inbox::LimitExceeded)
      expect(described_class.usage(account).fetch('whatsapp')).to eq(1)
    end

    it 'opens social channel capacity when a social pack is assigned' do
      expect { create(:channel_instagram, account: account) }.to raise_error(CustomExceptions::Inbox::LimitExceeded)
      described_class.assign!(account, 'essential', addons.merge('social_packs' => '1'), admin_id: admin.id)
      expect { create(:channel_instagram, account: account) }.to change(account.inboxes, :count).by(1)
      expect { create(:channel_instagram, account: account) }.to raise_error(CustomExceptions::Inbox::LimitExceeded)
    end

    it 'blocks resources excluded by the plan and permits them after an upgrade' do
      expect { create(:team, account: account) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { create(:automation_rule, account: account) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(account.reload.commercial_api_and_webhooks_enabled?).to be(false)

      described_class.assign!(account, 'team', addons, admin_id: admin.id)
      expect { create(:team, account: account) }.to change(account.teams, :count).by(1)
      expect { create(:automation_rule, account: account) }.to change(account.automation_rules, :count).by(1)
      expect(account.reload.commercial_api_and_webhooks_enabled?).to be(true)
    end

    it 'allows existing resources to be updated after a downgrade and restricts new resources' do
      described_class.assign!(account, 'professional', addons, admin_id: admin.id)
      team = create(:team, account: account)
      rule = create(:automation_rule, account: account)
      described_class.assign!(account, 'essential', addons, admin_id: admin.id)

      expect(team.update!(description: 'Existing team')).to be(true)
      expect(rule.update!(active: false)).to be(true)
      expect { create(:team, account: account) }.to raise_error(ActiveRecord::RecordInvalid)
      expect { create(:automation_rule, account: account) }.to raise_error(ActiveRecord::RecordInvalid)
    end
  end
end
