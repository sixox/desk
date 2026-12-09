require 'test_helper'

class SatisfactionFormsControllerTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  setup do
    @employee = make_user('Employee', 'sales', false)
    @manager = make_user('Manager', 'sales', true)
    @hr = make_user('HRManager', 'hr', true)
    @hr_employee = make_user('HRStaff', 'hr', false)
    @admin = make_user('Admin', 'admin', false)
    @period = SatisfactionSurveyPeriod.create!(year: 1500, half: 1, active_slot: 1,
      activated_by: @hr, questions: SatisfactionSurveyPeriod::QUESTION_BANK)
  end

  test 'ordinary users may submit and see only their own form' do
    sign_in @employee
    post submit_satisfaction_forms_path(period_id: @period.id), params: {
      user_id: @manager.id, survey_answers: { '1.1' => '5', '1.2' => 'skip', 'text1' => 'Private employee response' }
    }
    assert_response :see_other
    response = @period.responses.find_by!(user_id: @employee.id)
    assert_equal({ '1.1' => 5, '1.2' => 'skip', 'text1' => 'Private employee response' }, response.answers)
    assert_not @period.responses.exists?(user_id: @manager.id)
    get survey_satisfaction_forms_path(period_id: @period.id)
    assert_response :success
    assert_includes @response.body, 'Private employee response'
    post submit_satisfaction_forms_path(period_id: @period.id), params: { survey_answers: { '1.1' => '1' } }
    assert_equal 5, response.reload.answers['1.1']
    get result_satisfaction_forms_path(period_id: @period.id)
    assert_response :forbidden
    get individual_satisfaction_forms_path(period_id: @period.id)
    assert_response :forbidden
  end

  test 'manager aggregate does not contain names or written text' do
    @period.responses.create!(user: @employee, respondent_name: 'Unique Employee Identity', answers: { '1.1' => 5, 'text1' => 'Unique confidential prose' })
    sign_in @manager
    get result_satisfaction_forms_path(period_id: @period.id)
    assert_response :success
    assert_not_includes @response.body, 'Unique Employee Identity'
    assert_not_includes @response.body, 'Unique confidential prose'
    get individual_satisfaction_forms_path(period_id: @period.id)
    assert_response :forbidden
    get manage_satisfaction_forms_path
    assert_response :forbidden
  end

  test 'only HR managers and admins can view identified responses' do
    @period.responses.create!(user: @employee, respondent_name: 'Unique Employee Identity', answers: { 'text1' => 'Unique confidential prose' })
    sign_in @hr_employee
    get individual_satisfaction_forms_path(period_id: @period.id)
    assert_response :forbidden
    sign_out @hr_employee
    [@hr, @admin].each do |user|
      sign_in user
      get individual_satisfaction_forms_path(period_id: @period.id)
      assert_response :success
      assert_includes @response.body, 'Unique Employee Identity'
      assert_includes @response.body, 'Unique confidential prose'
      sign_out user
    end
  end

  test 'HR controls activation and closing, one active period only' do
    sign_in @hr
    post create_period_satisfaction_forms_path, params: { year: 1500, half: 2 }
    assert_equal 1, SatisfactionSurveyPeriod.active.count
    patch close_period_satisfaction_forms_path(period_id: @period.id)
    assert_not @period.reload.active?
    post create_period_satisfaction_forms_path, params: { year: 1500, half: 2 }
    assert SatisfactionSurveyPeriod.find_by!(year: 1500, half: 2).active?
    sign_out @hr
    sign_in @employee
    post submit_satisfaction_forms_path(period_id: @period.id), params: { survey_answers: { '1.1' => '5' } }
    assert_not @period.responses.exists?(user_id: @employee.id)
    post create_period_satisfaction_forms_path, params: { year: 1501, half: 1 }
    assert_response :forbidden
  end

  test 'archive snapshot stays read only and manager aggregate has no identities' do
    SatisfactionArchiveAnswer.insert_all!([{legacy_form_id: 987654321, legacy_question_id: 987654321, user_id: @employee.id,
      respondent_name: 'Historical identity marker', year: 1399, period: 1, category: 'Legacy category', question: 'Legacy question', answer: 6}])
    sign_in @employee
    patch update_all_satisfaction_forms_path, params: { satisfaction_forms: { '987654321' => { answer: 1 } } }
    assert_equal 6, SatisfactionArchiveAnswer.find_by!(legacy_form_id: 987654321).answer
    sign_out @employee
    sign_in @manager
    get result_satisfaction_forms_path(archive_key: '1399:1')
    assert_response :success
    assert_includes @response.body, 'Legacy question'
    assert_not_includes @response.body, 'Historical identity marker'
    get individual_satisfaction_forms_path(archive_key: '1399:1')
    assert_response :forbidden
  end

  private

  def make_user(name, role, manager)
    User.create!(email: "pulse-#{name.downcase}-#{SecureRandom.hex(6)}@example.test",
      password: 'Test-password-123!', first_name: name, last_name: 'Test', role: role, is_manager: manager)
  end
end
