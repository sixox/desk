class MeetingMinute < ApplicationRecord
  belongs_to :created_by, class_name: "User", optional: true
  has_many_attached :attachments
  has_many :comments, as: :commentable, dependent: :destroy

  def display_title
    title.presence || "Untitled meeting"
  end
end
