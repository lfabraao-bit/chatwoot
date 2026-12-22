require 'rails_helper'

RSpec.describe 'NexusZap commercial plan limits', type: :request do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:super_admin) { create(:super_admin) }
  let(:addons) { Nexuszap::CommercialPlans::ADDONS.index_with('0') }
  let(:session_headers) { admin.create_new_auth_token }
  let(:account_path) { "/api/v1/accounts/#{account.id}" }

  before do
    Nexuszap::CommercialPlans.assign!(account, 'essential', addons, admin_id: super_admin.id)
  end

  it 'rejects inviting another user at the limit through the dashboard endpoint' do
    expect do
      post "#{account_path}/agents", headers: session_headers,
                                    params: { name: 'New Agent', email: 'new-agent@example.com', role: :agent }, as: :json
    end.not_to change(account.account_users, :count)

    expect(response).to have_http_status(:payment_required)
  end

  it 'allows the included email inbox and rolls back the second channel when the quota is exhausted' do
    post "#{account_path}/inboxes", headers: session_headers,
                                     params: { name: 'First', channel: { type: 'email', email: 'first@example.com' } }, as: :json
    expect(response).to have_http_status(:success)

    expect do
      post "#{account_path}/inboxes", headers: session_headers,
                                       params: { name: 'Second', channel: { type: 'email', email: 'second@example.com' } }, as: :json
    end.not_to change { Channel::Email.where(account: account).count }

    expect(response).to have_http_status(:payment_required)
    expect(account.inboxes.where(channel_type: 'Channel::Email').count).to eq(1)
  end

  it 'allows dashboard access and blocks a personal access token until the integration entitlement is added' do
    get "#{account_path}/inboxes", headers: session_headers, as: :json
    expect(response).to have_http_status(:success)

    token_headers = { api_access_token: admin.access_token.token }
    get "#{account_path}/inboxes", headers: token_headers, as: :json
    expect(response).to have_http_status(:forbidden)

    Nexuszap::CommercialPlans.assign!(account, 'team', addons, admin_id: super_admin.id)
    get "#{account_path}/inboxes", headers: token_headers, as: :json
    expect(response).to have_http_status(:success)
  end

  it 'blocks a new API inbox and permits a normal website inbox' do
    post "#{account_path}/inboxes", headers: session_headers,
                                     params: { name: 'API', channel: { type: 'api', webhook_url: 'https://example.com' } }, as: :json
    expect(response).to have_http_status(:payment_required)
    expect(account.inboxes).to be_empty

    post "#{account_path}/inboxes", headers: session_headers,
                                     params: { name: 'Site', channel: { type: 'web_widget', website_url: 'https://example.com' } }, as: :json
    expect(response).to have_http_status(:success)
  end

  it 'blocks the public API for an existing API inbox after downgrading and permits it after restoring the entitlement' do
    Nexuszap::CommercialPlans.assign!(account, 'team', addons, admin_id: super_admin.id)
    channel = create(:channel_api, account: account)
    path = "/public/api/v1/inboxes/#{channel.identifier}"
    get path, as: :json
    expect(response).to have_http_status(:success)

    Nexuszap::CommercialPlans.assign!(account, 'essential', addons, admin_id: super_admin.id)
    get path, as: :json
    expect(response).to have_http_status(:forbidden)
    expect(channel.reload.inbox).to be_present
  end
end
