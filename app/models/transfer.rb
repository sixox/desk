class Transfer < ApplicationRecord
	belongs_to :withdraw_from_bank, class_name: 'Bank', foreign_key: 'withdraw_from'
	belongs_to :deposited_to_bank, class_name: 'Bank', foreign_key: 'deposited_to'
    has_many :transactions, as: :transactionable
    has_one_attached :document


  # Preserve the transfer's original two-step flow under the new role names.
  def confirmable_by?(actor)
    return false unless actor && !confirmed? && !rejected?
    (actor.ceo? && !coo_confirmed?) || (actor.vc? && coo_confirmed?)
  end

	validates :withdraw_amount, :deposited_amount, presence: true
end
