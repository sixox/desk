module ApplicationHelper
	include AmountConverter

	# def unread_notification_count
	# 	current_user.notifications.where(is_read: false).count
	# end
	def bootstrap_class_for_flash(type)
		case type
		when 'notice' then 'alert-success'
		when 'alert', 'error' then 'alert-danger'
		else 'alert-info'
		end
	end


	def currency_code_for(value)
		raw_currency = value.respond_to?(:currency) ? value.currency : value
		ApplicationRecord::CURRENCY_CODES.fetch(raw_currency.to_s.downcase, raw_currency.to_s.upcase.presence || "—")
	end

	def currency_tag(value)
		raw_currency = value.respond_to?(:currency) ? value.currency : value
		key = raw_currency.to_s.downcase
		color_key = %w[dollar dirham rial euro].include?(key) ? key : "default"
		content_tag(:span, currency_code_for(raw_currency), class: "currency-code currency-code--#{color_key}")
	end

	def risk_level_tag(project)
		if project.risk.present?
			case project.risk
			when 1..15
				content_tag(:small, "Low Risk", class: 'risk-low')
			when 16..25
				content_tag(:small, "Medium Risk", class: 'risk-medium')
			when 26..36
				content_tag(:small, "High Risk", class: 'risk-high')
			when 37..Float::INFINITY
				content_tag(:small, "Extreme Risk", class: 'risk-extreme')
			else
				content_tag(:small, "No Risk Data", class: 'no-risk')
			end
		else
			content_tag(:small, "No Risk Data", class: 'text-secondary')
		end


	end
end
