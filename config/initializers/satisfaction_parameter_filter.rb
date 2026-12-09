# Prevent response contents from appearing in ordinary request parameter logs.
Rails.application.config.filter_parameters += [:survey_answers, :satisfaction_forms, :answers]
