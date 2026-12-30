# Keep individual assessment responses out of request and Active Record logs.
Rails.application.config.filter_parameters += %i[feedback_answers answers_payload questions_payload]
