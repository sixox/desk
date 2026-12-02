class CustomersController < ApplicationController
  before_action :authenticate_user!

  before_action :authorize_customer_access!, only: %i[index show]
  before_action :authorize_customer_management!, only: %i[new create edit update destroy]
  before_action :set_customer, only: %i[show edit update destroy]

  def index
    @search = params[:q].to_s.strip
    @sort = %w[name recent].include?(params[:sort].to_s) ? params[:sort] : "name"

    # Portfolio KPIs are global and do not change when the directory is filtered.
    @customer_count = Customer.count

    pi_project_customers = Customer.where(
      id: Pi.where.not(project_id: nil).select(:customer_id)
    )

    ci_project_customers = Customer.where(
      id: Pi.joins(:cis)
            .where.not(cis: { project_id: nil })
            .select(:customer_id)
    )

    @customers_with_projects_count =
      pi_project_customers.or(ci_project_customers).distinct.count

    @customer_pi_count = Pi.count
    @customer_ci_count = Ci.count

    customers = Customer.includes(
      :user,
      pis: [
        :project,
        { cis: :project }
      ]
    )

    if @search.present?
      term = "%#{Customer.sanitize_sql_like(@search.downcase)}%"

      customers = customers.where(
        "LOWER(COALESCE(customers.name, '')) LIKE :term OR " \
        "LOWER(COALESCE(customers.nickname, '')) LIKE :term OR " \
        "LOWER(COALESCE(customers.company, '')) LIKE :term",
        term: term
      )
    end

    customers =
      if @sort == "recent"
        customers.order(updated_at: :desc, nickname: :asc)
      else
        customers.order(Arel.sql("LOWER(customers.nickname) ASC"), id: :asc)
      end

    @filtered_customer_count = customers.count
    @customers = customers.page(params[:page]).per(24)
  end

  def show
    @overview = Customer360::Overview.new(@customer)
  end

  def new
    @customer = current_user.customers.new
  end

  def edit
  end

  def create
    @customer = current_user.customers.new(customer_params)

    respond_to do |format|
      if @customer.save
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.prepend(
              "customer_items",
              partial: "customers/customer",
              locals: { customer: @customer }
            ),
            turbo_stream.update(
              "notices",
              partial: "shared/notices",
              locals: { notice: "Customer created successfully." }
            ),
            turbo_stream.update("remote_modal", "")
          ]
        end

        format.html do
          redirect_to customers_path, notice: "Customer created successfully."
        end
      else
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.replace(
              "remote_modal",
              partial: "shared/turbo_modal",
              locals: {
                modal_title: "New Customer",
                modal_subtitle: "Correct the highlighted fields.",
                modal_icon: "fa-user-plus",
                modal_size: "modal-lg",
                form_partial: "customers/form",
                form_locals: {
                  customer: @customer,
                  in_modal: true
                }
              }
            ),
            turbo_stream.update(
              "notices",
              partial: "shared/notices",
              locals: { alert: "Please correct the customer information." }
            )
          ], status: :unprocessable_entity
        end

        format.html do
          render :new, status: :unprocessable_entity
        end
      end
    end
  end

  def update
    respond_to do |format|
      if @customer.update(customer_params)
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.replace(
              "customer_item_#{@customer.id}",
              partial: "customers/customer",
              locals: { customer: @customer }
            ),
            turbo_stream.update(
              "customer-show-title",
              @customer.name.presence || @customer.nickname.to_s.titleize
            ),
            turbo_stream.update(
              "customer-show-subtitle",
              "#{@customer.company.presence || 'Individual customer'} · #{@customer.nickname}"
            ),
            turbo_stream.update(
              "notices",
              partial: "shared/notices",
              locals: { notice: "Customer updated successfully." }
            ),
            turbo_stream.update("remote_modal", "")
          ]
        end

        format.html do
          redirect_to customer_path(@customer),
                      notice: "Customer updated successfully."
        end
      else
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.replace(
              "remote_modal",
              partial: "shared/turbo_modal",
              locals: {
                modal_title: "Edit Customer",
                modal_subtitle: "Correct the highlighted information.",
                modal_icon: "fa-user-pen",
                modal_size: "modal-lg",
                form_partial: "customers/form",
                form_locals: {
                  customer: @customer,
                  in_modal: true
                }
              }
            ),
            turbo_stream.update(
              "notices",
              partial: "shared/notices",
              locals: { alert: "Please correct the customer information." }
            )
          ], status: :unprocessable_entity
        end

        format.html do
          render :edit, status: :unprocessable_entity
        end
      end
    end
  end

  def destroy
    respond_to do |format|
      @customer.destroy
      format.turbo_stream do
        render turbo_stream: turbo_stream.remove("customer_item_#{@customer.id}")
      end
    end
  end

  private

  def set_customer
    @customer = Customer.find(params[:id])
  end

  def customer_params
    params.require(:customer).permit(:name, :nickname, :company)
  end

  def authorize_customer_access!
    return if current_user.is_manager || current_user.sales?

    redirect_to root_path,
                alert: "You are not authorized to access customer information."
  end

  def authorize_customer_management!
    return if current_user.sales?

    redirect_to customers_path,
                alert: "You are not authorized to manage customers."
  end
end
