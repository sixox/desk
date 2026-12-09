Correction: fixed deferred ERB interpolation in the installer. Tested execution against a synthetic checkout containing the expected source snippets. Full Rails tests not run.

# Desk — PI Forecast IRI, Currency Codes & Typography

This update changes existing application files only. It adds no permanent Rails files,
no migrations, and does not change stored currency values.

## 1. Restore IRI in PI and Project forecasts

The original CTTD-based calculation is restored as a shared `Pi#forecast_iri` model method
and displayed in both:

- PI forecast (`app/views/pis/_forecast.html.erb`)
- Project PI workspace forecast (`app/views/projects/_workspace_pi.html.erb`)

The historical formula and conversion/rounding behavior are preserved:

`(profit / total forecast cost * 365) / CTTD`

The original calculation produces a percentage, so the IRI is displayed as a percentage.
If forecast inputs or CTTD are missing/zero, the value displays as `—`.

## 2. Currency display

The displayed codes are standardized:

- dollar → USD
- dirham → AED
- rial → IRR
- euro → EUR

The database still stores the existing values (`dollar`, `dirham`, `rial`, `euro`).
Form options display ISO codes while retaining the original submitted values.

Currency codes are smaller than the amounts and use a distinct color. This is applied to
PI, Project, CI, SWIFT, project-linked Payment Order and customer project-detail displays,
as well as generated PI/CI documents.

## 3. Typography

The existing `project_show.scss` receives scoped font-size improvements for Project and PI
details, forecasts, finance, CI and Payment Order sections. PI index, PI review modal,
Project list and CI index text are also made slightly larger.

## Installation

1. Extract the ZIP into your Desk project root.
2. Run:

   `ruby patches/apply_forecast_iri_currency.rb`

3. Review the changes using `git diff`.
4. Run:

   `ruby -c app/models/application_record.rb`

   `ruby -c app/models/pi.rb`

   `ruby -c app/helpers/application_helper.rb`

5. Run your Rails test suite and check PI and Project forecasts in desktop and mobile views.
6. Delete the temporary `patches/` folder and this README after applying.

The installer checks all expected source snippets before writing any file. If your working
files differ from the current GitHub version, it stops without writing the staged changes.
It does not commit or push to GitHub.
