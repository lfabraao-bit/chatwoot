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
end
