#!/usr/bin/env ruby
# Run from the Desk project root:
# ruby patches/apply_forecast_iri_currency.rb

ROOT = Dir.pwd
STAGED = {}

def read_file(relative_path)
  path = File.join(ROOT, relative_path)
  raise "Missing file: #{relative_path}" unless File.file?(path)
  File.read(path)
end

def replace_exact(content, relative_path, old_text, new_text, expected = 1)
  count = content.scan(Regexp.new(Regexp.escape(old_text))).length
  raise "#{relative_path}: expected #{expected} match(es), found #{count}:\n#{old_text}" unless count == expected
  content.gsub(old_text) { new_text }
end

def patch_file(relative_path, replacements)
  content = read_file(relative_path)
  replacements.each do |old_text, new_text, expected|
    content = replace_exact(content, relative_path, old_text, new_text, expected || 1)
  end
  STAGED[relative_path] = content
end

raise "Patch already applied: CURRENCY_CODES exists in ApplicationRecord." if read_file("app/models/application_record.rb").include?("CURRENCY_CODES =")

# Shared model currency codes. The database values are not changed.
STAGED["app/models/application_record.rb"] = <<~'RUBY'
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
RUBY

patch_file("app/helpers/application_helper.rb", [
  [
    "\n\n\tdef risk_level_tag(project)",
    "\n\n\tdef currency_code_for(value)\n" \
    "\t\traw_currency = value.respond_to?(:currency) ? value.currency : value\n" \
    "\t\tApplicationRecord::CURRENCY_CODES.fetch(raw_currency.to_s.downcase, raw_currency.to_s.upcase.presence || \"—\")\n" \
    "\tend\n\n" \
    "\tdef currency_tag(value)\n" \
    "\t\traw_currency = value.respond_to?(:currency) ? value.currency : value\n" \
    "\t\tkey = raw_currency.to_s.downcase\n" \
    "\t\tcolor_key = %w[dollar dirham rial euro].include?(key) ? key : \"default\"\n" \
    "\t\tcontent_tag(:span, currency_code_for(raw_currency), class: \"currency-code currency-code--\#{color_key}\")\n" \
    "\tend\n\n\tdef risk_level_tag(project)",
    1
  ]
])

# Historical PI IRI calculation, preserving its original currency conversion and rounding.
patch_file("app/models/pi.rb", [
  [
    "   CURRENCY = ['dollar', 'dirham', 'rial', 'euro']\n",
    "   CURRENCY = ['dollar', 'dirham', 'rial', 'euro']\n" \
    "   FORECAST_COST_FIELDS = %i[purchase packing_cost transport custom_cost freight insurance inspection other_cost internal_commission foreign_commission].freeze\n",
    1
  ],
  [
    "  scope :without_project, -> {",
    "  # Historical CTTD-based IRI used in the original PI forecast.\n" \
    "  # Preserve its original currency basis and cost rounding.\n" \
    "  def forecast_iri\n" \
    "    values = FORECAST_COST_FIELDS.map { |attribute| public_send(attribute) }\n" \
    "    return nil unless values.all?(&:present?) && unit_price.present? && cttd.to_d.positive?\n\n" \
    "    total_cost = values.sum { |value| value.to_d }\n" \
    "    return nil if total_cost.zero?\n\n" \
    "    unit = unit_price.to_d * (currency.to_s.downcase == \"dollar\" ? BigDecimal(\"1\") : BigDecimal(\"3.67\"))\n" \
    "    profit = unit - total_cost.to_i\n\n" \
    "    (profit / total_cost * 365) / cttd.to_d\n" \
    "  end\n\n" \
    "  scope :without_project, -> {",
    1
  ]
])

# PI forecast partial, with IRI restored and ISO currency codes.
old_forecast = read_file("app/views/pis/_forecast.html.erb")
raise "PI forecast source did not match the expected historical version." unless old_forecast.include?("Interest (legacy)") && old_forecast.include?("pi.cttd")

STAGED["app/views/pis/_forecast.html.erb"] = <<~'ERB'
  <%
    costs = [
      [:purchase, 'Purchase'],
      [:packing_cost, 'Packing'],
      [:transport, 'Transport'],
      [:custom_cost, 'Custom & Port'],
      [:freight, 'Freight'],
      [:insurance, 'Insurance'],
      [:inspection, 'Inspection'],
      [:other_cost, 'Other Cost'],
      [:internal_commission, 'Internal Commission'],
      [:foreign_commission, 'Foreign Commission']
    ]

    items = costs.map { |attribute, label| [label, pi.public_send(attribute)] }
    entered = items.all? { |_, value| value.present? }
    sum = items.sum { |_, value| value.to_d }

    # Keep the existing forecast basis for the Profit Margin metric.
    unit = pi.unit_price.to_d * (pi.currency == 'dollar' ? 1 : BigDecimal('3.67'))
    profit = unit - sum.to_i
    margin = entered && pi.unit_price.present? && !unit.zero? ? profit / unit * 100 : nil
    iri = pi.forecast_iri

    fmt = ->(value) { number_with_precision(value, precision: 2, delimiter: ',') }
  %>

  <section class="pi-forecast border rounded-3 p-3" style="background:rgba(25,135,84,.045)">
    <div class="d-flex justify-content-between align-items-center flex-wrap gap-2 mb-3">
      <h5 class="mb-0"><i class="fa-solid fa-chart-pie text-success me-1"></i> Forecast</h5>
      <small class="text-body-secondary">Internal management</small>
    </div>

    <div class="row g-3 mb-3">
      <div class="col-6">
        <small class="text-body-secondary d-block">Sales by</small>
        <%= pi.sales_by.presence || '—' %>
      </div>
      <div class="col-6">
        <small class="text-body-secondary d-block">Customer Settlement Time (CTTD)</small>
        <%= pi.cttd.present? ? "#{pi.cttd} days" : '—' %>
      </div>
    </div>

    <div class="row g-2">
      <% items.each do |label, value| %>
        <div class="col-md-6">
          <div class="d-flex justify-content-between align-items-center gap-2 py-2 px-2">
            <span class="text-body-secondary"><%= label %></span>
            <strong class="text-nowrap">
              <% if value.present? %>
                <%= fmt.call(value) %> <%= currency_tag(pi.currency) %>
              <% else %>
                —
              <% end %>
            </strong>
          </div>
        </div>
      <% end %>
    </div>

    <div class="d-flex justify-content-between align-items-center border-top mt-2 pt-3 mb-3">
      <strong>Total entered costs</strong>
      <strong><%= fmt.call(sum) %> <%= currency_tag(pi.currency) %></strong>
    </div>

    <div class="row g-2">
      <% [['Profit Margin', margin], ['IRI · دوره بازگشت سرمایه', iri]].each do |label, value| %>
        <div class="col-6">
          <div class="pi-forecast__metric border rounded-2 p-3 text-center h-100">
            <small class="text-body-secondary d-block"><%= label %></small>
            <span class="fs-4 <%= value && value.negative? ? 'text-danger' : 'text-success' %>">
              <%= value.nil? ? '—' : "#{fmt.call(value)}%" %>
            </span>
          </div>
        </div>
      <% end %>
    </div>

    <small class="d-block text-body-secondary mt-3">
      Forecast figures are estimates. IRI uses the historical CTTD-based calculation.
    </small>
  </section>
ERB

# Project PI workspace.
patch_file("app/views/projects/_workspace_pi.html.erb", [
  ["  currency = pi.currency.to_s.upcase\n", "", 1],
  [
    "  forecast_margin =\n    if forecast_sales_value.positive?\n      forecast_profit_total / forecast_sales_value * 100\n    end\n",
    "  forecast_margin =\n    if forecast_sales_value.positive?\n      forecast_profit_total / forecast_sales_value * 100\n    end\n\n  forecast_iri = pi.forecast_iri\n",
    1
  ],
  ["<%= currency %>", "<%= currency_tag(pi.currency) %>", 9],
  [
    '<%= pi.shipment_rate.present? ? "#{currency} #{number_with_delimiter(pi.shipment_rate)}" : "—" %>',
    '<% if pi.shipment_rate.present? %><%= currency_tag(pi.currency) %> <%= number_with_delimiter(pi.shipment_rate) %><% else %>—<% end %>',
    1
  ],
  [
    "<%= pi.commission.present? ?\n              \"\#{currency} \#{number_with_delimiter(pi.commission)} / MT\" : \"—\" %>",
    '<% if pi.commission.present? %><%= currency_tag(pi.currency) %> <%= number_with_delimiter(pi.commission) %> / MT<% else %>—<% end %>',
    1
  ],
  [
    "                choices: Pi::CURRENCY,",
    "                choices: Pi::CURRENCY.map { |value| [currency_code_for(value), value] },",
    1
  ],
  [
    '        <div class="project-pi-forecast__note">',
    "        <div class=\"project-pi-forecast__iri\">\n" \
    "          <div>\n" \
    "            <span>IRI · دوره بازگشت سرمایه</span>\n" \
    "            <small>Based on CTTD: <%= pi.cttd.presence || \"—\" %> days</small>\n" \
    "          </div>\n" \
    "          <strong class=\"<%= forecast_iri && forecast_iri.negative? ? 'is-negative' : 'is-positive' %>\">\n" \
    "            <%= forecast_iri.present? ? \"\#{number_with_precision(forecast_iri, precision: 2)}%\" : \"—\" %>\n" \
    "          </strong>\n" \
    "        </div>\n\n" \
    "        <div class=\"project-pi-forecast__note\">",
    1
  ]
])

# Legacy PI card used on project-related pages.
patch_file("app/views/pis/_pi.html.erb", [
  ["<td><%= pi.unit_price %></td>", "<td><%= pi.unit_price %> <%= currency_tag(pi.currency) %></td>", 1],
  ["<td><%= pi.total_price %></td>", "<td><%= pi.total_price %> <%= currency_tag(pi.currency) %></td>", 1]
])

# PI directory and PI review modal.
patch_file("app/views/pis/index.html.erb", [
  ['<div class="container-fluid py-3">', '<div class="container-fluid py-3 pi-index">', 1],
  ['style="font-size:13px;--bs-table-bg:transparent;"', 'style="font-size:14px;--bs-table-bg:transparent;"', 1],
  ["<%= pi.currency %>", "<%= currency_tag(pi.currency) %>", 2]
])

patch_file("app/views/pis/_full_pi.html.erb", [
  ["class: 'erp-form'", "class: 'erp-form pi-full-view'", 1],
  ["<small><%= pi.currency %></small>", "<%= currency_tag(pi.currency) %>", 2],
  [
    %q{['Commission / MT', pi.commission.present? ? "$#{pi.commission}" : nil]},
    %q{['Commission / MT', pi.commission.present? ? safe_join([number_with_delimiter(pi.commission), currency_tag(pi.currency)], ' ') : nil]},
    1
  ]
])

patch_file("app/views/pis/_form.html.erb", [
  ["choices: Pi::CURRENCY,", "choices: Pi::CURRENCY.map { |value| [currency_code_for(value), value] },", 1]
])

# Project page and legacy project timeline partials.
patch_file("app/views/projects/_project.html.erb", [
  ["<%= pi.currency&.upcase %>", "<%= currency_tag(pi.currency) %>", 1]
])

patch_file("app/views/projects/_section_pi.html.erb", [
  ["<small> <%= @project.pi.currency %></small>", "<%= currency_tag(@project.pi.currency) %>", 1]
])

patch_file("app/views/projects/_section_advance.html.erb", [
  ["<small class=\"text-secondary\"><%= swift.currency %></small>", "<%= currency_tag(swift.currency) %>", 1],
  ["<small> <%= @project.pi.currency %></small>", "<%= currency_tag(@project.pi.currency) %>", 1]
])

patch_file("app/views/projects/_section_balance.html.erb", [
  ['<small style="font-size: 9px;"><%= @project.pi.currency %></small>', '<%= currency_tag(@project.pi.currency) %>', 3],
  ['<small class="text-secondary"><%= swift.currency %></small>', '<%= currency_tag(swift.currency) %>', 1],
  ['Total <%= currency.upcase %>:', 'Total <%= currency_tag(currency) %>:', 1],
  ['<small> <%= @project.pi.currency %></small>', '<%= currency_tag(@project.pi.currency) %>', 1]
])

patch_file("app/views/projects/_workspace_cis.html.erb", [
  ["currency = pi&.currency.to_s.upcase", "currency = currency_tag(pi&.currency)", 1],
  ["<small><%= currency %></small>", "<%= currency %>", 4],
  ["<small><%= ci_swift.currency.to_s.upcase %></small>", "<%= currency_tag(ci_swift.currency) %>", 1],
  [
    "<small>\n                      <%= ci_swift.bank&.currency.to_s.upcase.presence || \"—\" %>\n                    </small>",
    "<%= currency_tag(ci_swift.bank&.currency) %>",
    1
  ]
])

patch_file("app/views/projects/_workspace_finance.html.erb", [
  ["<small><%= swift.currency.to_s.upcase %></small>", "<%= currency_tag(swift.currency) %>", 1],
  [
    "<small>\n                    <%= swift.bank&.currency.to_s.upcase.presence || \"—\" %>\n                  </small>",
    "<%= currency_tag(swift.bank&.currency) %>",
    1
  ],
  ["<small><%= order.currency.to_s.upcase %></small>", "<%= currency_tag(order.currency) %>", 1]
])

patch_file("app/views/projects/_payment_orders.html.erb", [
  ["<%= report[:currency].humanize %>", "<%= currency_tag(report[:currency]) %>", 1],
  ["<%= order.currency.to_s.humanize %>", "<%= currency_tag(order.currency) %>", 1]
])

patch_file("app/views/projects/list.html.erb", [
  ['<div class="mx-auto mt-1">', '<div class="mx-auto mt-1 project-list-page">', 1],
  [
    "<td><small><%= project.pi&.unit_price.to_i %></small></td>",
    "<td><small><%= project.pi&.unit_price.to_i %> <%= currency_tag(project.pi&.currency) %></small></td>",
    2
  ]
])

# CI, SWIFT and payment-order pages and forms associated with project records.
patch_file("app/views/cis/index.html.erb", [
  ['currency = pi&.currency.to_s.upcase.presence || "—"', "currency = currency_tag(pi&.currency)", 2],
  ["<small><%= currency %></small>", "<%= currency %>", 1],
  ["<%= number_with_delimiter(swift.amount) %> <%= swift.currency.to_s.upcase %>", "<%= number_with_delimiter(swift.amount) %> <%= currency_tag(swift.currency) %>", 2]
])

patch_file("app/views/cis/_ci.html.erb", [
  ["<%= pi&.currency %>", "<%= currency_tag(pi&.currency) %>", 2]
])

patch_file("app/views/cis/_form.html.erb", [
  ["<%= pi.currency %>", "<%= currency_tag(pi.currency) %>", 1]
])

patch_file("app/views/swifts/index.html.erb", [
  ["<small><%= swift.currency.to_s.upcase %></small>", "<%= currency_tag(swift.currency) %>", 1],
  ["<small><%= swift.bank&.currency.to_s.upcase %></small>", "<%= currency_tag(swift.bank&.currency) %>", 1]
])

patch_file("app/views/swifts/_swift_amount_confirm.html.erb", [
  ['<small class="fs-6"><%= @swift.currency.to_s.upcase %></small>', '<%= currency_tag(@swift.currency) %>', 1],
  ['["#{bank.name} – #{bank.currency}", bank.id]', '["#{bank.name} – #{bank.currency_code}", bank.id]', 1]
])

patch_file("app/views/swifts/_form.html.erb", [
  ["form.select :currency, Pi::CURRENCY,", "form.select :currency, Pi::CURRENCY.map { |value| [currency_code_for(value), value] },", 1]
])

patch_file("app/views/payment_orders/index.html.erb", [
  ["<small><%= pi.currency %></small>", "<%= currency_tag(pi.currency) %>", 1],
  ["<%= transfer.withdraw_from_bank.currency %>", "<%= currency_tag(transfer.withdraw_from_bank.currency) %>", 1],
  ["<%= transfer.deposited_to_bank.currency %>", "<%= currency_tag(transfer.deposited_to_bank.currency) %>", 1]
])

patch_file("app/views/payment_orders/_form.html.erb", [
  [
    "options_for_select(Pi::CURRENCY, selected: form.object.currency),",
    "options_for_select(Pi::CURRENCY.map { |value| [currency_code_for(value), value] }, selected: form.object.currency),",
    1
  ]
])

patch_file("app/views/customers/_project_swifts.html.erb", [
  [
    "<small class=\"timeline-small\">\n                  <%= swift.currency %>\n                </small>",
    "<%= currency_tag(swift.currency) %>",
    1
  ],
  ['<small class="text-success" style="font-size: 10px;">dirham</small>', '<%= currency_tag("dirham") %>', 2]
])

patch_file("app/views/customers/_project_cis.html.erb", [
  ['<small class="timeline-small" style="font-size: 10px ;"><%= ci.pi.currency %></small>', '<%= currency_tag(ci.pi.currency) %>', 1],
  ['<small class="text-success" style="font-size: 10px;"><%= pi.currency %></small>', '<%= currency_tag(pi.currency) %>', 1]
])

# Generated PI/CI documents use the same currency codes.
patch_file("app/services/docx_generator.rb", [
  ['model_object.currency == "dollar" ? "USD" : "AED"', "model_object.currency_code", 1],
  ["model_object.currency.upcase", "model_object.currency_code", 1],
  ['model_object.pi.currency == "dollar" ? "USD" : "AED"', "model_object.pi.currency_code", 1],
  ["model_object.pi.currency.upcase", "model_object.pi.currency_code", 1]
])

patch_file("app/views/shared/t.html.erb", [
  ['model_object.currency == "dollar" ? "USD" : "AED"', "model_object.currency_code", 1],
  ["model_object.currency.upcase", "model_object.currency_code", 1],
  ['model_object.pi.currency == "dollar" ? "USD" : "AED"', "model_object.pi.currency_code", 1],
  ["model_object.pi.currency.upcase", "model_object.pi.currency_code", 1]
])

# Existing stylesheet only.
css_path = "app/assets/stylesheets/project_show.scss"
css = read_file(css_path)
marker = "/* DESK CURRENCY CODES + READABLE PROJECT TYPOGRAPHY */"
raise "Typography/currency styles already exist in #{css_path}." if css.include?(marker)

css << "\n\n" << <<~'SCSS'
  /* DESK CURRENCY CODES + READABLE PROJECT TYPOGRAPHY */

  .currency-code {
    display: inline-block;
    margin-left: .14em;
    font-size: .78em !important;
    font-weight: 850;
    letter-spacing: .045em;
    line-height: 1.2;
    white-space: nowrap;
    vertical-align: baseline;
  }

  .currency-code--dollar { color: #356ac3 !important; }
  .currency-code--dirham { color: #118b78 !important; }
  .currency-code--rial { color: #7956b5 !important; }
  .currency-code--euro { color: #ad741f !important; }
  .currency-code--default { color: #64748b !important; }

  .pi-forecast { font-size: 14px; }

  .pi-forecast .small,
  .pi-forecast small { font-size: 12px !important; }

  .pi-forecast__metric {
    display: flex;
    flex-direction: column;
    justify-content: center;
    gap: 5px;
    min-height: 96px;
    background: rgba(255, 255, 255, .82);
  }

  .pi-forecast__metric > span { font-weight: 800; }

  .pi-full-view { font-size: 14px; }

  .pi-full-view .small,
  .pi-full-view small { font-size: 12px !important; }

  .pi-index .table { font-size: 14px !important; }

  .pi-index .table thead,
  .pi-index .table .small { font-size: 12px !important; }

  .project-list-page .table { font-size: 13px; }
  .project-list-page .table small { font-size: 11px; }

  .ci-index { font-size: 14px; }
  .ci-index table { font-size: 13px; }
  .ci-index small { font-size: 12px; }

  .project-show .project-pi-card__identity span,
  .project-show .project-pi-card__details-grid > div > span,
  .project-show .project-pi-forecast__eyebrow,
  .project-show .project-pi-forecast__private,
  .project-show .project-pi-forecast__cost-item > span,
  .project-show .project-pi-forecast__summary > div > span,
  .project-show .project-pi-forecast__totals > div > span {
    font-size: 10px !important;
  }

  .project-show .project-pi-card__identity strong,
  .project-show .project-pi-card__details-grid > div > strong {
    font-size: 13px !important;
  }

  .project-show .project-pi-card__commercial > div > span { font-size: 11px !important; }
  .project-show .project-pi-card__commercial strong { font-size: 15px !important; }

  .project-show .project-pi-forecast__cost-item strong,
  .project-show .project-pi-forecast__summary strong,
  .project-show .project-pi-forecast__totals strong {
    font-size: 14px !important;
  }

  .project-show .project-pi-forecast__note,
  .project-show .project-finance__footnote { font-size: 11px !important; }

  .project-show .project-finance__summary-item > span { font-size: 9px !important; }
  .project-show .project-finance__summary-item > strong { font-size: 14px !important; }

  .project-show .project-po-line__number,
  .project-show .project-po-line__amount strong { font-size: 12px !important; }

  .project-show .project-po-line__relation,
  .project-show .project-po-line__shared,
  .project-show .project-po-line__status .badge,
  .project-show .project-po-line__date,
  .project-show .project-po-line__hidden { font-size: 10px !important; }

  .project-show .project-ci-paper__table th { font-size: 9px !important; }

  .project-show .project-ci-paper__table td,
  .project-show .project-ci-paper__table td strong { font-size: 11px !important; }

  .project-show .project-ci-paper__table td small { font-size: 10px !important; }

  .project-pi-forecast__iri {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 14px;
    margin-top: 11px;
    padding: 13px 15px;
    border: 1px solid #dfe3f7;
    border-radius: 10px;
    background: linear-gradient(115deg, #f1f3ff 0%, #fff 100%);
  }

  .project-pi-forecast__iri > div {
    display: flex;
    flex-direction: column;
    gap: 4px;
  }

  .project-pi-forecast__iri span {
    color: #5965ae;
    font-size: 11px;
    font-weight: 850;
  }

  .project-pi-forecast__iri small {
    color: #858da8;
    font-size: 10px;
  }

  .project-pi-forecast__iri strong {
    color: #4e5db7;
    font-size: 21px;
    font-weight: 900;
    white-space: nowrap;
  }

  .project-pi-forecast__iri strong.is-negative { color: #bd4652; }

  @media (max-width: 575.98px) {
    .project-pi-forecast__iri { align-items: flex-start; }
    .project-pi-forecast__iri strong { font-size: 19px; }
  }
SCSS

STAGED[css_path] = css

# All source snippets have been checked before any file is written.
STAGED.each do |relative_path, content|
  File.write(File.join(ROOT, relative_path), content)
end

puts "Applied PI forecast IRI and ISO currency display updates."
puts "Updated #{STAGED.size} existing files."
puts "No new application files, migrations, commits or pushes were created."
puts "Stored currency values remain unchanged."
