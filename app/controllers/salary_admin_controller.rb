class SalaryAdminController < ApplicationController
  before_action :authenticate_user!

  def index
    @months = ShamsiMonth.order(id: :desc)
    @latest_month = @months.find_by(id: params[:month_id]) || @months.first
    @rebuild_month = ShamsiMonth.order(start_at: :desc).first

    return unless (current_user.is_manager || current_user.ceo?) && @latest_month

    @can_review_all = current_user.ceo? || ((current_user.hr? || current_user.accounting?) &&
      current_user.is_manager) || current_user.id == 17 || current_user.vc? ||
      current_user.cob? || current_user.admin?
    @can_account = current_user.admin? || (current_user.accounting? && current_user.is_manager)

    scope = @latest_month.salary_archives.joins(user: :salary_profile)
    scope = scope.where(user_id: current_user.direct_reports.pluck(:id) | [current_user.id]) unless @can_review_all

    @payroll_count = scope.count
    @manager_count = scope.where.not(manager_confirmed_at: nil).count
    @hr_count = scope.where(hr_confirmed: true).count
    @accounting_count = scope.where(accounting_confirmed: true).count
    @can_rebuild = current_user.admin? && @latest_month.id == @rebuild_month&.id &&
      !@latest_month.finalized? && !@latest_month.salary_archives.where(accounting_confirmed: true).exists?
  end
end
