require "test_helper"
require "securerandom"

class FeedbackAssessmentsTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers
  include Rails.application.routes.url_helpers
  def setup
    @hr=make_user(first_name:"مریم", last_name:"احمدی",role:"hr",is_manager:true)
    @proc=make_user(first_name:"علی",last_name:"رضایی",role:"procurement",is_manager:true)
    @filler=make_user(first_name:"سارا",last_name:"محمدی",role:"sales")
    @subject=make_user(first_name:"محسن",last_name:"دهقانی",role:"sales")
    @other=make_user(first_name:"سینا",last_name:"کاظمی",role:"hr",is_manager:false)
    @admin=make_user(first_name:"مدیر",last_name:"سیستم",role:"admin",is_manager:true)
    @form=assign("general",@filler,@subject)
  end
  def assign(type, filler, subject, title: "ارزیابی عملکرد ۱۴۰۵")
    period = FeedbackAssessmentPeriod.find_or_create_by!(title: title) { |record| record.created_by = @hr }
    FeedbackAssessment.create!(feedback_assessment_period: period, form_type:type,filler:filler,subject:subject,created_by:@hr)
  end
  def make_user(**attributes)
    User.create!(**attributes, email: "assessment-#{SecureRandom.hex(8)}@example.test", password: "ExamplePassword123!")
  end

  # Switch the authenticated user for each request; keep the tests readable.
  def h(user)
    sign_in user
    {}
  end
  def finalize(form=@form)
    code=form.questions.first.fetch("code")
    assert form.record_response(actor:form.filler,values:{code=>"5"},finalize:true,missing_as_unobserved:true,expected_version:form.lock_version)
    form.reload
  end
  def test_question_bank
    assert_equal [31,47,51], %w[general manager project_manager].map { |type| FeedbackAssessmentQuestionnaire.count_for(type) }
    assert_equal 51, FeedbackAssessmentQuestionnaire.for_type("project_manager").map { |q| q["code"] }.uniq.size
    assert_equal FeedbackAssessmentQuestionnaire.for_type("general"), FeedbackAssessmentQuestionnaire.for_type("manager").first(31)
    assert_equal FeedbackAssessmentQuestionnaire.for_type("manager"), FeedbackAssessmentQuestionnaire.for_type("project_manager").first(47)
  end
  def test_assignment_roles_and_display
    get new_feedback_assessment_path,headers:h(@hr)
    assert_response :success
    assert_select 'input[name="feedback_period[title]"]',1
    assert_select 'div.fb-batch-list select[data-row-field="type"]',1

    [@proc,@filler,@other,@admin].each do |user|
      get new_feedback_assessment_path, headers:h(user)
      assert_response :forbidden
      post feedback_assessments_path, headers:h(user),params:{feedback_period:{title:"test",assignments:{"0"=>{filler_id:@filler.id,subject_id:@subject.id,form_type:"manager"}}}}
      assert_response :forbidden
    end
    assert_difference "FeedbackAssessment.count",1 do
      post feedback_assessments_path,headers:h(@hr),params:{feedback_period:{title:"دوره دوم",assignments:{"0"=>{filler_id:@filler.id,subject_id:@subject.id,form_type:"manager",created_by_id:@other.id,answers_payload:"invalid"}}}}
      assert_response :see_other
    end
    manager_form=FeedbackAssessment.where(created_by: @hr).order(:id).last
    assert_equal @hr.id,manager_form.created_by_id
    assert_equal 47,manager_form.question_count
    assert_empty manager_form.answers
    other_form=assign("project_manager",@subject,@filler,title:"Hidden!")
    get feedback_assessments_path,headers:h(@filler)
    assert_response :success
    assert_includes response.body,"دوره دوم"
    refute_includes response.body,"Hidden!"

    assert_raises(ActiveRecord::RecordNotFound) { get feedback_assessment_path(other_form),headers:h(@filler) }
    assert_raises(ActiveRecord::RecordNotFound) { patch feedback_assessment_path(other_form),headers:h(@filler),params:{intent:"submit"} }
    get feedback_assessment_path(manager_form),headers:h(@filler)
    assert_response :success
    assert_select "fieldset.fb-question",47
    assert_select "input[type=radio]",282

    get feedback_assessment_path(assign("project_manager",@filler,@subject)),headers:h(@filler)
    assert_select "fieldset.fb-question",51
    assert_select "input[type=radio]",306
  end
  def test_period_batch_and_add_more
    params = {feedback_period: {title: "ارزیابی سال ۱۴۰۶", assignments: {
      "0" => {filler_id: @filler.id, subject_id: @subject.id, form_type: "general"},
      "3" => {filler_id: @other.id, subject_id: @subject.id, form_type: "manager"},
      "7" => {filler_id: @filler.id, subject_id: @other.id, form_type: "project_manager"}
    }}}
    assert_difference "FeedbackAssessmentPeriod.count", 1 do
      assert_difference "FeedbackAssessment.count", 3 do
        post feedback_assessments_path, headers:h(@hr), params:params
        assert_response :see_other
      end
    end
    period = FeedbackAssessmentPeriod.find_by!(title:"ارزیابی سال ۱۴۰۶")
    assert_equal [31,47,51], period.feedback_assessments.order(:id).map(&:question_count)
    assert_equal [period.title], period.feedback_assessments.pluck(:title).uniq
    assert_redirected_to results_feedback_assessments_path(period_id: period.id)
    follow_redirect!
    assert_select ".fb-table tbody tr", 3
    assert_select ".fb-result-group", 2
    get new_feedback_assessment_path(period_id:period.id),headers:h(@hr)
    assert_response :success
    assert_select 'input[type=text][name="feedback_period[title]"]', 0
    assert_no_difference "FeedbackAssessmentPeriod.count" do
      assert_difference "FeedbackAssessment.count", 1 do
        post feedback_assessments_path(period_id:period.id), headers:h(@hr), params:{feedback_period:{title:"IGNORED", assignments:{"0"=>{filler_id:@hr.id,subject_id:@other.id,form_type:"general"}}}}
        assert_response :see_other
      end
    end
    assert_equal 4, period.feedback_assessments.count
    assert_equal "ارزیابی سال ۱۴۰۶", period.feedback_assessments.last.title
    assert_no_difference ["FeedbackAssessment.count", "FeedbackAssessmentPeriod.count"] do
      post feedback_assessments_path(period_id:period.id),headers:h(@hr),params:params
      assert_response :unprocessable_entity
    end
    assert_no_difference ["FeedbackAssessment.count", "FeedbackAssessmentPeriod.count"] do
      post feedback_assessments_path,headers:h(@hr),params:{feedback_period:{title:"invalid",assignments:{"0"=>{filler_id:@filler.id,subject_id:@subject.id,form_type:"manager"},"1"=>{filler_id:@filler.id,subject_id:"",form_type:"general"}}}}
      assert_response :unprocessable_entity
    end
    # Duplicates inside a brand new batch must also roll back its parent.
    row = {filler_id:@filler.id,subject_id:@subject.id,form_type:"manager"}
    assert_no_difference ["FeedbackAssessment.count", "FeedbackAssessmentPeriod.count"] do
      post feedback_assessments_path, headers:h(@hr), params:{feedback_period:{title:"Duplicate batch",assignments:{"0"=>row,"1"=>row}}}
      assert_response :unprocessable_entity
      assert_select 'input[type=text][name="feedback_period[title]"][value="Duplicate batch"]',1
    end
    assert_no_difference ["FeedbackAssessment.count", "FeedbackAssessmentPeriod.count"] do
      post feedback_assessments_path(period_id:period.id),headers:h(@hr),params:{feedback_period:{title:period.title}}
      assert_response :unprocessable_entity
    end
    # New title alone is allowed; later assignments use the existing period ID.
    assert_difference "FeedbackAssessmentPeriod.count", 1 do
      assert_no_difference "FeedbackAssessment.count" do
        post feedback_assessments_path,headers:h(@hr),params:{feedback_period:{title:"Empty cycle"}}
        assert_response :see_other
      end
    end
    get results_feedback_assessments_path(period_id:period.id),headers:h(@proc)
    assert_response :success
    assert_select ".fb-table tbody tr",4
    refute_includes response.body, @form.title
    get new_feedback_assessment_path(period_id:period.id), headers:h(@proc)
    assert_response :forbidden
    get results_feedback_assessments_path(period_id:period.id),headers:h(@filler)
    assert_response :forbidden
    get feedback_assessments_path,headers:h(@filler)
    assert_response :success
    assert_select ".fb-person-period",2
    assert_select ".fb-assignment",3
    finalize(period.feedback_assessments.first)
    finalize(@form)
    get export_feedback_assessments_path(period_id:period.id),headers:h(@hr)
    assert_response :success
    csv=CSV.parse(response.body.sub(/\A\uFEFF/,""))
    assert_equal 32,csv.size
    assert_equal [period.title],csv.drop(1).map { |row| row[1] }.uniq
  end

  def test_draft_final_and_privacy
    code=@form.questions.first.fetch("code")
    get feedback_assessment_path(@form),headers:h(@filler)
    assert_response :success
    assert_select "fieldset.fb-question",31
    patch feedback_assessment_path(@form),headers:h(@filler),params:{intent:"draft",lock_version:"0",feedback_answers:{code=>"4"}}
    assert_response :see_other
    @form.reload
    assert_equal({code=>"4"},@form.answers)
    assert_equal "draft",@form.status_key
    patch feedback_assessment_path(@form),headers:h(@filler),params:{intent:"submit",lock_version:"0",feedback_answers:{code=>"1"},missing_as_unobserved:"1"}
    assert_response :unprocessable_entity
    assert_equal "4",@form.reload.answers[code]
    patch feedback_assessment_path(@form),headers:h(@filler),params:{intent:"submit",lock_version:@form.lock_version,feedback_answers:{code=>"5"}}
    assert_response :unprocessable_entity
    assert_equal "4",@form.reload.answers[code]
    refute @form.submitted?
    patch feedback_assessment_path(@form),headers:h(@filler),params:{intent:"submit",lock_version:@form.lock_version,feedback_answers:{code=>"4","wrong"=>"5"},missing_as_unobserved:"1"}
    assert_response :unprocessable_entity
    patch feedback_assessment_path(@form),headers:h(@filler),params:{intent:"submit",lock_version:@form.lock_version,feedback_answers:{code=>"4"},missing_as_unobserved:"1"}
    assert_response :see_other
    @form.reload
    assert @form.submitted?
    assert_equal 31,@form.answered_count
    assert_equal 30,@form.answers.values.count("na")
    patch feedback_assessment_path(@form),headers:h(@filler),params:{intent:"draft",lock_version:@form.lock_version,feedback_answers:{code=>"1"}}
    assert_response :see_other
    assert_equal "4",@form.reload.answers[code]
    get feedback_assessment_path(@form),headers:h(@filler)
    assert_response :success
    assert_select ".fb-question",0
    assert_select ".fb-completion",1
    assert_match /no-store/,response.headers["Cache-Control"]
    assert !@form.update(answers_payload:"{}")
  end
  def test_manager_results_and_csv
    finalize
    form2=assign("manager",@hr,@subject)
    finalize(form2)
    assign("project_manager",@other,@subject)
    [@filler,@subject,@other,@admin].each do |user|
      get results_feedback_assessments_path,headers:h(user)
      assert_response :forbidden
      get result_feedback_assessment_path(@form),headers:h(user)
      assert_response :forbidden
      get export_feedback_assessments_path,headers:h(user)
      assert_response :forbidden
    end
    [@hr,@proc].each do |user|
      get results_feedback_assessments_path,headers:h(user)
      assert_response :success
      assert_select ".fb-period-card",1
      get results_feedback_assessments_path(period_id: @form.feedback_assessment_period_id), headers:h(user)
      assert_response :success
      assert_select ".fb-result-group",1
      assert_select ".fb-table tbody tr",3
      assert_match /no-store/,response.headers["Cache-Control"]
      assert_select "a[href*='/export']",user==@hr ? 1 : 0

      get result_feedback_assessment_path(@form),headers:h(user)
      assert_response :success
      assert_select ".fb-result-question",31

    end
    get export_feedback_assessments_path,headers:h(@proc)
    assert_response :forbidden
    get export_feedback_assessments_path,headers:h(@hr),params:{form_type:"general"}
    assert_response :success
    assert_match /text\/csv/,response.media_type
    csv=CSV.parse(response.body.sub(/\A\uFEFF/,""))
    assert_equal 32,csv.size
    assert_equal "5",csv[1][13]
    assert_equal 30,csv.drop(1).count { |row| row[13].nil? || row[13].empty? }
    stats=FeedbackAssessmentReport.summarize(FeedbackAssessment.where(created_by: @hr).to_a)
    assert_equal 3,stats[:assigned]
    assert_equal 2,stats[:submitted]
    assert_equal 5.0,stats[:mean]
    assert_equal 76,stats[:not_observed]
    assert_equal "'=1+1",FeedbackAssessmentReport.safe_cell("=1+1")
    get results_feedback_assessments_path,headers:h(@hr),params:{period_id: @form.feedback_assessment_period_id, form_type:"project_manager"}
    assert_response :success
    assert_select ".fb-group-score strong",text:/—/
    assert_raises(ActiveRecord::RecordNotFound) { get result_feedback_assessment_path(FeedbackAssessment.where(created_by: @hr).order(:id).last),headers:h(@hr) }
  end
end
