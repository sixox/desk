class CisController < ApplicationController
  before_action :authenticate_user!
  before_action :find_project,
                only: %i[new create edit update],
                if: -> { params[:project_id].present? }
  before_action :require_ci_management_access,
                only: %i[new create edit update toggle_sent destroy]

  def index
    load_ci_list
  end

  def not_sent
    load_ci_list(not_sent: true)
    render :index
  end

  def new
    unless @project&.pi
      redirect_to projects_path,
                  alert: "Create a Proforma Invoice before adding a CI."
      return
    end

    @ci = @project.cis.build(pi: @project.pi, user: current_user)
  end

  def create
    unless @project&.pi
      redirect_to projects_path,
                  alert: "A project with an existing PI is required."
      return
    end

    @ci = @project.cis.build(ci_params)
    @ci.user = current_user
    @ci.pi = @project.pi

    if @ci.save
      redirect_to project_path(@project, anchor: "project-finance"),
                  notice: "CI created successfully.",
                  status: :see_other
    else
      respond_to do |format|
        format.turbo_stream { render :new, status: :unprocessable_entity }
        format.html do
          redirect_to project_path(@project, anchor: "project-finance"),
                      alert: @ci.errors.full_messages.to_sentence,
                      status: :see_other
        end
      end
    end
  end

  def edit
    @ci = if @project.present?
            @project.cis.find(params[:id])
          else
            Ci.find(params[:id])
          end
    @project ||= @ci.project
  end

  def update
    @ci = if @project.present?
            @project.cis.find(params[:id])
          else
            Ci.find(params[:id])
          end
    @project ||= @ci.project

    if @ci.update(ci_params)
      redirect_to project_path(@project, anchor: "project-finance"),
                  notice: "CI was successfully updated.",
                  status: :see_other
    else
      respond_to do |format|
        format.turbo_stream do
          render :edit, status: :unprocessable_entity
        end

        format.html do
          redirect_to project_path(@project, anchor: "project-finance"),
                      alert: @ci.errors.full_messages.to_sentence,
                      status: :see_other
        end
      end
    end
  end

  def toggle_sent
    @ci = Ci.includes(:project).find(params[:id])

    @ci.with_lock do
      @ci.update!(sent: !@ci.sent?)
    end

    redirect_back fallback_location: ci_return_path(@ci),
                  notice: "CI sent status was successfully updated.",
                  status: :see_other
  rescue ActiveRecord::RecordInvalid
    redirect_back fallback_location: ci_return_path(@ci),
                  alert: "CI sent status could not be updated.",
                  status: :see_other
  end

  def destroy
    @ci = Ci.find(params[:id])
    destination = ci_return_path(@ci)
    @ci.destroy!

    respond_to do |format|
      format.turbo_stream do
        render turbo_stream: turbo_stream.remove("ci_item_#{@ci.id}")
      end
      format.html do
        redirect_to destination,
                    notice: "CI was successfully deleted.",
                    status: :see_other
      end
    end
  end

  private

  def load_ci_list(not_sent: false)
    @in_page = not_sent ? "not_sent" : "index"
    allowed_sorts = %w[project_number_desc ci_number pi_number issue_date]
    @sort_by = allowed_sorts.include?(params[:sort_by].to_s) ?
      params[:sort_by].to_s : "project_number_desc"
    @search = params[:search].to_s.strip

    @total_ci_count = Ci.count
    @not_sent_count = Ci.where(sent: [false, nil]).count
    @sent_count = Ci.where(sent: true).count
    @paid_count = Ci.joins(:swift)
                    .where(swifts: { confirmed: true, rejected: [false, nil] })
                    .count
    @pending_swift_count = Ci.joins(:swift)
                             .where(swifts: { confirmed: [false, nil], rejected: [false, nil] })
                             .count

    relation = Ci
      .left_joins(:project, pi: :customer)
      .includes(
        :project,
        :account,
        { pi: :customer },
        { swift: :bank }
      )
      .with_attached_document

    relation = relation.where(sent: [false, nil]) if not_sent

    if @search.present?
      term = "%#{ActiveRecord::Base.sanitize_sql_like(@search.downcase)}%"
      relation = relation.where(
        <<~SQL.squish,
          LOWER(COALESCE(cis.number, '')) LIKE :term OR
          LOWER(COALESCE(pis.number, '')) LIKE :term OR
          LOWER(COALESCE(projects.number, '')) LIKE :term OR
          LOWER(COALESCE(customers.nickname, '')) LIKE :term OR
          LOWER(COALESCE(customers.company, '')) LIKE :term OR
          LOWER(COALESCE(pis.product, '')) LIKE :term
        SQL
        term: term
      )
    end

    @cis = sort_cis(relation, @sort_by).page(params[:page]).per(20)
  end

  def sort_cis(query, sort_by)
    case sort_by
    when "ci_number"
      query.reorder(Arel.sql("cis.number DESC, cis.id DESC"))
    when "pi_number"
      query.reorder(Arel.sql("pis.number DESC, cis.id DESC"))
    when "issue_date"
      query.reorder(Arel.sql("cis.issue_date DESC, cis.id DESC"))
    else
      query.reorder(Arel.sql("projects.number DESC, cis.id DESC"))
    end
  end

  def ci_params
    params.require(:ci).permit(
      :number,
      :issue_date,
      :validity,
      :net_weight,
      :gross_weight,
      :advance_payment,
      :balance_payment,
      :total_price,
      :bank_account,
      :account_id,
      :document
    )
  end

  def find_project
    @project = Project.find(params[:project_id])
  end

  def can_manage_ci?
    current_user.sales? ||
      current_user.logistics? ||
      current_user.admin? ||
      (current_user.is_manager && current_user.procurement?) ||
      current_user.ceo? ||
      current_user.cob?
  end

  def require_ci_management_access
    head :forbidden unless can_manage_ci?
  end

  def ci_return_path(ci)
    if ci&.project.present?
      project_path(ci.project, anchor: "project-finance")
    else
      cis_path
    end
  end
end
