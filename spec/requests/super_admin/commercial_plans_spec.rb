require 'rails_helper'

RSpec.describe 'Super admin commercial plans', type: :request do
  let(:account) { create(:account) }
  let(:super_admin) { create(:super_admin) }
  let(:addons) { Nexuszap::CommercialPlans::ADDONS.index_with('0') }
  let(:path) { '/super_admin/commercial_plans' }

  it 'denies ordinary account administrators access to the catalog and assignment' do
    user = create(:user, account: account, role: :administrator)
    sign_in user
    get path
    expect(response).to have_http_status(:redirect)
    patch "#{path}/assignment", params: { account_id: account.id, assignment: { plan: 'team', addons: addons } }
    expect(response).to have_http_status(:redirect)
    expect(account.reload.internal_attributes[Nexuszap::CommercialPlans::ACCOUNT_KEY]).to be_nil
  end

  it 'renders the catalog and saves an assignment as a super administrator' do
    sign_in super_admin, scope: :super_admin
    get path
    expect(response).to have_http_status(:ok)
    expect(response.body).to include('Essencial', 'Profissional', 'Equipe')
    patch "#{path}/assignment", params: { account_id: account.id, assignment: { plan: 'team', addons: addons } }
    expect(response).to have_http_status(:redirect)
    follow_redirect!
    expect(response).to have_http_status(:ok)
    expect(Nexuszap::CommercialPlans.assignment(account.reload)['plan']).to eq('team')
  end

  it 'updates catalog quantities through the administrative form' do
    sign_in super_admin, scope: :super_admin
    limits = Nexuszap::CommercialPlans.catalog.fetch('essential').fetch('limits').merge('users' => '2')
    patch "#{path}/catalog", params: { plan_key: 'essential', plan: { name: 'Essencial', limits: limits, integrations: '0' } }
    expect(response).to have_http_status(:redirect)
    expect(Nexuszap::CommercialPlans.catalog.fetch('essential').fetch('limits')).to include('users' => 2)
  end
end
