# Desk — 360 Assessment

This is an independent module for sixox/desk (Rails 7). The old Assessment Survey and all payroll, profile, projects, and cars data remain unchanged.

## Install

From your Desk repository root, after committing/backing up local changes:

```bash
unzip -o ~/Downloads/desk-assessment-360-v1.zip -d .
rails db:migrate
yarn build:css
```

Restart Rails. For production, follow your normal deployment and assets precompilation steps. The new menu item is **Human Resources → 360 Assessment**. The module path is `/assessment-360`.

The ZIP contains full replacements for `config/routes.rb`, `app/views/shared/_sidebar.html.erb`, `app/views/layouts/application.html.erb`, and `app/assets/stylesheets/application.bootstrap.scss`, based on the Desk Git revision inspected on December 30, 2026. If local changes were made to these files after that revision, merge the small module integration changes instead of blindly overwriting them.

## Access and workflow

- Any signed-in user can see their own assigned forms.
- HR + is_manager: assign forms, review submitted results and initiation/completion status, export CSV.
- Procurement + is_manager: view the same results, no creation or export.
- All other roles, including admin alone and the assessed person, have no results access.
- Each assignment has one title, assessor, subject, and form type. An optional relationship can distinguish self/superior/peer/subordinate feedback. Same title + subject groups assignments in the results dashboard.
- The questionnaire is saved as a versioned snapshot at assignment, including the exact 51 source questions. The three types include 31, 47, and 51 questions respectively. 
- Assigned assessors can save drafts, then submit. Unanswered questions explicitly marked unobserved (or converted through the final-submit checkbox) do not count as zero. Submitted answers are locked. The filler sees a confirmation receipt, not the result.
- Only submitted numeric responses count in results. The common mean uses only general questions; total means weight each numeric answer equally, not each assessor or group equally.
- CSV is UTF-8 BOM, one row per question for finalized assignments matching the filters; unobserved scores are empty. 
- Historical 360 forms retain user foreign keys, so a user referenced by an assignment cannot be hard-deleted without first resolving the saved assessment history. Use the existing user-management workflow with care.

## Testing

```bash
rails test test/integration/feedback_assessments_test.rb
```

The implementation was also exercised using an isolated Rails 7.0.8.7/SQLite integration harness with the module's actual controller, model, migration, services and views (100 assertions passed); it did not use Desk's production database. The native integration test is included for the actual Desk environment. The exact question text was checked against every row in the provided workbook. Responsive page previews and rating progress were checked at desktop and mobile widths.
