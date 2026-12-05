class MessagesController < ApplicationController
  before_action :authenticate_user!
  before_action :set_user, only: %i[index unread sent received observed add_tag]
  before_action :set_message, only: %i[show edit update add_observer add_tag]
  before_action :set_users, only: %i[new edit add_observer]
  before_action :authorize_message_access!, only: %i[show add_tag]
  before_action :authorize_message_edit!, only: %i[edit update]
  before_action :authorize_observer_management!, only: %i[add_observer]

  def index
    load_messages(params[:folder].presence || "all")
  end

  def unread
    load_messages("unread")
    render :index
  end

  def sent
    load_messages("sent")
    render :index
  end

  def received
    load_messages("inbox")
    render :index
  end

  def observed
    load_messages("observed")
    render :index
  end

  def new
    @message = Message.new(sender: current_user)
  end

  def create
    @message = Message.new(message_params)
    @message.sender = current_user

    Message.transaction do
      @message.save!
      selected_observer_ids(@message).each do |observer_id|
        @message.message_observers.create!(observer_id: observer_id)
      end
    end

    redirect_to messages_path, notice: "Message was successfully created.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    set_users
    render :new, status: :unprocessable_entity
  end

  def edit
  end

  def update
    old_receiver_id = @message.receiver_id

    Message.transaction do
      @message.update!(message_params)

      if old_receiver_id != @message.receiver_id
        @message.message_status&.destroy!
        @message.create_message_status!(
          user: @message.receiver,
          status: "unread",
          star: false
        )
      end

      observer_ids = selected_observer_ids(@message)
      if observer_ids.empty?
        @message.message_observers.destroy_all
      else
        @message.message_observers.where.not(observer_id: observer_ids).destroy_all
      end
      existing_ids = @message.message_observers.pluck(:observer_id)

      (observer_ids - existing_ids).each do |observer_id|
        @message.message_observers.create!(observer_id: observer_id)
      end
    end

    redirect_to message_path(@message), notice: "Message was successfully updated.", status: :see_other
  rescue ActiveRecord::RecordInvalid
    set_users
    render :edit, status: :unprocessable_entity
  end

  def show
    if @message.sender_id == current_user.id
      @message.update(star: false) if @message.star?
    elsif @message.receiver_id == current_user.id
      @message.message_status&.update(status: "read", star: false)
    else
      @message.message_observers.find_by(observer_id: current_user.id)&.update(read: true, star: false)
    end

    @receiver = @message.receiver
    @receiver_status = @message.message_status
    @observers = @message.message_observers.includes(:observer).order(:created_at)
    @acts = @message.acts.includes(:user).order(:created_at)
    @message_tag = @message.message_tags.find_by(user_id: current_user.id)
    @can_edit_message = @message.editable_by?(current_user)
    @can_manage_observers = [@message.sender_id, @message.receiver_id].include?(current_user.id)
    @current_user_act = @acts.find { |act| act.user_id == current_user.id }
  end

  def add_observer
    # The GET request opens the observer-picker modal.
    # Only the POST request should process the selected observer IDs.
    return if request.get?

    observer_ids = Array(params[:observer_ids]).reject(&:blank?).map(&:to_i).uniq
    allowed_ids = @users.where(id: observer_ids).pluck(:id)

    if allowed_ids.empty?
      redirect_to message_path(@message, format: :html),
                  alert: "Select at least one new observer.",
                  status: :see_other
      return
    end

    Message.transaction do
      allowed_ids.each do |observer_id|
        @message.message_observers.create!(observer_id: observer_id)
      end
    end

    redirect_to message_path(@message, format: :html),
                notice: "Observers were successfully added.",
                status: :see_other
  rescue ActiveRecord::RecordInvalid
    redirect_to message_path(@message, format: :html),
                alert: "One or more observers could not be added.",
                status: :see_other
  end

  def add_tag
    tag = params[:tag].to_s.strip.titleize

    if tag.blank?
      redirect_to message_path(@message), alert: "Tag cannot be blank."
      return
    end

    message_tag = @message.message_tags.find_or_initialize_by(user: current_user)
    message_tag.tag = tag

    if message_tag.save
      redirect_to message_path(@message), notice: "Tag was successfully saved."
    else
      redirect_to message_path(@message), alert: "Failed to save tag: #{message_tag.errors.full_messages.join(', ')}"
    end
  end

  private

  def load_messages(folder)
    allowed = %w[all inbox unread sent observed updates read]
    @folder = allowed.include?(folder.to_s) ? folder.to_s : "all"
    @folder_title = {
      "all" => "All Messages", "inbox" => "Inbox", "unread" => "Unread",
      "sent" => "Sent", "observed" => "Observed", "updates" => "Updates", "read" => "Read"
    }.fetch(@folder)

    @search = params[:q].to_s.strip
    @tag = params[:tag].to_s
    @date_from = params[:date_from].to_s
    @date_to = params[:date_to].to_s
    @sort = %w[newest oldest subject_az subject_za].include?(params[:sort].to_s) ? params[:sort] : "newest"
    @department_options = User.roles.keys.sort.map { |role| [role.titleize, role] }
    @department = params[:department].to_s
    @department = "" unless User.roles.key?(@department)
    @department_match = params[:department_match].to_s
    @department_match = "others" unless %w[others sender receiver observers].include?(@department_match)
    @with_attachments = params[:attachments] == "1"
    @tags = MessageTag.where(user_id: @user.id).distinct.order(:tag).pluck(:tag)

    @folder_counts = {
      all: participant_messages.count,
      inbox: @user.received_messages.count,
      unread: unread_message_scope.count,
      sent: @user.sent_messages.count,
      observed: @user.observed_messages.distinct.count,
      updates: updated_message_scope.count,
      read: read_message_scope.count
    }

    scope = message_scope_for_folder
    scope = filter_by_department(scope)

    if @search.present?
      term = "%#{Message.sanitize_sql_like(@search.downcase)}%"
      matching_users = User.where(
        "LOWER(COALESCE(first_name, '')) LIKE :term OR LOWER(COALESCE(last_name, '')) LIKE :term OR LOWER(COALESCE(email, '')) LIKE :term",
        term: term
      ).select(:id)
      user_sql = matching_users.to_sql

      scope = scope.where(
        "LOWER(COALESCE(messages.subject, '')) LIKE :term OR " \
        "LOWER(COALESCE(messages.body, '')) LIKE :term OR " \
        "messages.sender_id IN (#{user_sql}) OR messages.receiver_id IN (#{user_sql})",
        term: term
      )
    end

    if @tag.present?
      scope = scope.joins(:message_tags)
                   .where(message_tags: { user_id: @user.id, tag: @tag })
                   .distinct
    end

    scope = scope.joins(:files_attachments).distinct if @with_attachments

    if (from_date = parsed_date(@date_from))
      scope = scope.where("messages.created_at >= ?", from_date.beginning_of_day)
    end
    if (to_date = parsed_date(@date_to))
      scope = scope.where("messages.created_at <= ?", to_date.end_of_day)
    end

    @message_count = scope.distinct.count(:id)

    scope = scope.includes(
      :sender, :receiver, :message_status, :message_observers,
      :observers, :acts, :comments, :message_tags
    ).with_attached_files

    scope = case @sort
            when "oldest" then scope.order(created_at: :asc, id: :asc)
            when "subject_az" then scope.order(Arel.sql("LOWER(messages.subject) ASC"), created_at: :desc)
            when "subject_za" then scope.order(Arel.sql("LOWER(messages.subject) DESC"), created_at: :desc)
            else scope.order(created_at: :desc, id: :desc)
            end

    @messages = scope.page(params[:page]).per(15)
    @in_page = @folder
  end

  # Narrow the existing mailbox relation; never expand the user's access.
  def filter_by_department(scope)
    return scope if @department.blank?

    users = User.where(role: @department)
    if @department_match == "others"
      users = users.where.not(id: @user.id)
    end
    user_ids = users.select(:id)
    observer_message_ids = MessageObserver.where(observer_id: user_ids).select(:message_id)

    case @department_match
    when "sender"
      scope.where(sender_id: user_ids)
    when "receiver"
      scope.where(receiver_id: user_ids)
    when "observers"
      scope.where(id: observer_message_ids)
    else
      scope.where(sender_id: user_ids)
        .or(scope.where(receiver_id: user_ids))
        .or(scope.where(id: observer_message_ids))
    end
  end

  def participant_messages
    Message.where(sender_id: @user.id)
      .or(Message.where(receiver_id: @user.id))
      .or(Message.where(id: MessageObserver.where(observer_id: @user.id).select(:message_id)))
  end

  def unread_message_scope
    received = MessageStatus.where(user_id: @user.id, status: "unread").select(:message_id)
    observed = MessageObserver.where(observer_id: @user.id, read: [false, nil]).select(:message_id)
    Message.where(id: received).or(Message.where(id: observed))
  end

  def read_message_scope
    received = MessageStatus.where(user_id: @user.id).where.not(status: "unread").select(:message_id)
    observed = MessageObserver.where(observer_id: @user.id, read: true).select(:message_id)
    Message.where(id: received).or(Message.where(id: observed))
  end

  def updated_message_scope
    sent = Message.where(sender_id: @user.id, star: true).select(:id)
    received = MessageStatus.where(user_id: @user.id, star: true).select(:message_id)
    observed = MessageObserver.where(observer_id: @user.id, star: true).select(:message_id)
    Message.where(id: sent).or(Message.where(id: received)).or(Message.where(id: observed))
  end

  def message_scope_for_folder
    case @folder
    when "inbox" then @user.received_messages
    when "unread" then unread_message_scope
    when "sent" then @user.sent_messages
    when "observed" then @user.observed_messages.distinct
    when "updates" then updated_message_scope
    when "read" then read_message_scope
    else participant_messages
    end
  end

  def parsed_date(value)
    Date.iso8601(value) if value.present?
  rescue ArgumentError
    nil
  end

  def selected_observer_ids(message)
    ids = Array(params.dig(:message, :observer_ids))
    ids = Array(params[:observer_ids]) if ids.empty?
    ids = ids.reject(&:blank?).map(&:to_i).uniq
    excluded = [2, 4, 25, 28, 30, 34, message.sender_id, message.receiver_id]
    User.where(id: ids).where.not(id: excluded.compact).pluck(:id)
  end

  def message_params
    params.require(:message).permit(:subject, :body, :receiver_id, files: []).tap do |permitted|
      permitted[:subject] = permitted[:subject].to_s.strip if permitted[:subject].present?
      permitted[:body] = permitted[:body].to_s.strip if permitted[:body].present?
    end
  end

  def set_user
    @user = current_user
  end

  def set_users
    excluded = [2, 4, 8, 17, 21, 25, 28, 30, 34, 35, 38, 40, 43, current_user.id]

    if action_name == "add_observer" && @message.present?
      excluded.concat([@message.sender_id, @message.receiver_id])
      excluded.concat(@message.message_observers.pluck(:observer_id))
    end

    @users = User.where.not(id: excluded.compact.uniq).by_name
  end

  def set_message
    @message = Message.find(params[:id])
  end

  def authorize_message_access!
    return if current_user.admin?
    return if @message.sender_id == current_user.id
    return if @message.receiver_id == current_user.id
    return if @message.message_observers.exists?(observer_id: current_user.id)

    redirect_to messages_path, alert: "You are not authorized to view this message."
  end

  def authorize_message_edit!
    return if @message.editable_by?(current_user)

    redirect_to message_path(@message),
                alert: "Only the sender can edit this message before anyone reads it."
  end

  def authorize_observer_management!
    return if [@message.sender_id, @message.receiver_id].include?(current_user.id)

    redirect_to message_path(@message),
                alert: "Only the sender or receiver can manage observers."
  end
end
