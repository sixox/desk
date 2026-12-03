class ApplicationController < ActionController::Base
  include AmountConverter

  helper_method :count_not_confirmed_vacations
  helper_method :unread_messages_count
  helper_method :unread_messages_preview

  private

  def unread_messages_count
    return 0 unless user_signed_in?

    received = MessageStatus.where(user_id: current_user.id, status: "unread").select(:message_id)
    observed = MessageObserver.where(observer_id: current_user.id, read: [false, nil]).select(:message_id)

    @unread_messages_count ||= Message.where(id: received)
      .or(Message.where(id: observed))
      .distinct
      .count(:id)
  end

  def unread_messages_preview
    return Message.none unless user_signed_in?

    received = MessageStatus.where(user_id: current_user.id, status: "unread").select(:message_id)
    observed = MessageObserver.where(observer_id: current_user.id, read: [false, nil]).select(:message_id)

    @unread_messages_preview ||= Message
      .includes(:sender, :receiver)
      .where(id: received)
      .or(Message.includes(:sender, :receiver).where(id: observed))
      .order(created_at: :desc, id: :desc)
      .limit(6)
  end

  def count_not_confirmed_vacations
    return 0 unless user_signed_in?

    @count_not_confirmed_vacations ||= Vacation
      .joins(:user)
      .where(users: { role: current_user.role }, confirm: [nil, false])
      .count
  end
end
