class SuperAdmin::CommercialPlansController < SuperAdmin::ApplicationController
  protect_from_forgery with: :exception
  rescue_from Nexuszap::CommercialPlans::InvalidInput, with: :invalid_input

  def show
    @catalog = Nexuszap::CommercialPlans.catalog
    @accounts = Account.order(:name, :id).page(params[:page]).per(25)
  end

  def catalog
    Nexuszap::CommercialPlans.update_plan!(params[:plan_key].to_s, catalog_params, admin_id: current_super_admin.id)
    redirect_to super_admin_commercial_plans_path, notice: t('super_admin.commercial_plans.saved')
  end

  def assignment
    @account = Account.find(params[:account_id])
    @catalog = Nexuszap::CommercialPlans.catalog
    @assignment = Nexuszap::CommercialPlans.assignment(@account)
    @limits = Nexuszap::CommercialPlans.effective_limits(@assignment, catalog: @catalog)
    @usage = Nexuszap::CommercialPlans.usage(@account)
  end

  def update_assignment
    account = Account.find(params[:account_id])
    input = params.require(:assignment).permit(:plan, addons: Nexuszap::CommercialPlans::ADDONS)
    Nexuszap::CommercialPlans.assign!(account, input[:plan].to_s, input[:addons], admin_id: current_super_admin.id)
    redirect_to assignment_super_admin_commercial_plans_path(account_id: account.id), notice: t('super_admin.commercial_plans.saved')
  end

  private

  def catalog_params
    params.require(:plan).permit(:name, :integrations, limits: Nexuszap::CommercialPlans::FIELDS)
  end

  def invalid_input
    redirect_to super_admin_commercial_plans_path, alert: t('super_admin.commercial_plans.invalid_input')
  end
end
