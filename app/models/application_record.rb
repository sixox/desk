class ApplicationRecord < ActiveRecord::Base
  primary_abstract_class

  CURRENCY_CODES = {
    "dollar" => "USD",
    "dirham" => "AED",
    "rial" => "IRR",
    "euro" => "EUR"
  }.freeze

  def currency_code
    return "—" unless has_attribute?(:currency)

    raw_currency = self[:currency].to_s
    CURRENCY_CODES.fetch(raw_currency.downcase, raw_currency.upcase.presence || "—")
  end
end
