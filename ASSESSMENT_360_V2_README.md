# Desk — 360 Assessment V2 (Periods)

This is the update for the V1 package. Install V1 first if you have not already done so. The ZIP only contains the added or changed 360-module files; no shared routes, sidebar, layout, or other module files are replaced.

## Install from Desk root

```bash
unzip -o ~/Downloads/desk-assessment-360-v2-periods.zip -d .
rails db:migrate
yarn build:css
```

Restart Rails. Deploy to production using your usual process, including asset precompilation where applicable. Back up the database before migration as with any schema change.

## Workflow

1. **Human Resources → 360 Assessment → ایجاد دوره**: enter the title once.
2. Select the subject, evaluator, questionnaire type, and (optionally) their relationship on each assignment row. Add or copy rows as needed. The copy button preserves subject/type/relationship and clears evaluator. Up to 200 nonempty rows per submission; add further batches to the same period at any time.
3. Save the period and assignments in one transaction. A period may also be created without assignments. A failed or duplicate row rolls back the batch. The same evaluator/subject/form-type combination cannot be added twice to one period through this UI. Different types and different periods are independent.
4. **دوره‌ها و نتایج** shows all evaluation periods. Open any period for its overview, individual results, filters, and assignment list. HR can add forms or export that period's results; HR can also export all periods from the overview.
5. Users' assigned forms are grouped by period under **ارزیابی‌های من**. Original questionnaire wording, draft/final submission, score rules, and access permissions remain unchanged.

## Upgrade safety

The new migration creates `feedback_assessment_periods` and adds a foreign key to V1 forms. Existing forms with exactly the same title are assigned to a single period. It does NOT recreate or modify questionnaire snapshots, responses, submission state, timestamps, IDs, or lock versions. The existing title column remains a compatibility snapshot; new assignments copy their title from the period. Period title is immutable in this release. Existing duplicate assignments are left untouched.

Migration up/down/up and the complete revised integration suite (152 assertions) were tested in an isolated Rails 7 / SQLite harness, with the module's actual models, migration, services, controller, and views. The native integration test is included for your Desk deployment:

```bash
rails test test/integration/feedback_assessments_test.rb
```

The migration has not been run on your production database.
