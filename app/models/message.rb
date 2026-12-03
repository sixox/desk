class Message < ApplicationRecord
  belongs_to :sender, class_name: "User"
  belongs_to :receiver, class_name: "User"

  has_many :message_observers, dependent: :destroy
  has_many :observers, through: :message_observers, source: :observer
  has_one :message_status, dependent: :destroy
  has_many :acts, dependent: :destroy
  has_many :message_tags, dependent: :destroy
  has_many :tagged_users, through: :message_tags, source: :user

  has_many_attached :files
  has_many :comments, as: :commentable, dependent: :destroy

  after_create :create_receiver_status
  before_save :sanitize_body

  validates :sender_id, presence: true,
            exclusion: { in: ->(message) { [message.receiver_id] }, message: "cannot be the same as receiver" }
  validates :receiver_id, :subject, :body, presence: true

  def read_by?(user)
    return true if sender_id == user.id

    if receiver_id == user.id
      status = message_status
      status.present? && status.status != "unread"
    else
      record = message_observers.detect { |observer| observer.observer_id == user.id }
      !!record&.read?
    end
  end

  def editable_before_read_by_anyone?
    message_status&.status == "unread" && message_observers.none?(&:read?)
  end

  def editable_by?(user)
    sender_id == user.id && editable_before_read_by_anyone?
  end

  def self.ransackable_attributes(_auth_object = nil)
    %w[id subject created_at updated_at]
  end

  def self.ransackable_associations(_auth_object = nil)
    %w[sender receiver]
  end

  def star_message!(current_user)
    ActiveRecord::Base.transaction do
      update!(star: true) unless sender_id == current_user.id
      message_status&.update!(star: true) unless receiver_id == current_user.id
      message_observers.where.not(observer_id: current_user.id).update_all(star: true)
      touch
    end
    true
  rescue StandardError => e
    Rails.logger.error("Failed to star message: #{e.message}")
    false
  end

  def star_for_user(user)
    if sender_id == user.id
      star
    elsif receiver_id == user.id
      message_status&.star
    else
      message_observers.find { |record| record.observer_id == user.id }&.star
    end
  end

  private

  def sanitize_body
    self.body = body.to_s.strip if body.present?
  end

  def create_receiver_status
    create_message_status(user: receiver, status: "unread")
  end
end
