require "test_helper"

class MeetingMinutesAccessTest < ActionDispatch::IntegrationTest
  include Devise::Test::IntegrationHelpers

  # Do not depend on unrelated legacy fixtures.
  self.fixture_table_names = []

  setup do
    @owner = create_user("creator")
    @recipient = create_user("recipient")
    @other = create_user("other-manager")
    @employee = create_user("employee", manager: false)
    @minute = MeetingMinute.new(title: "Private management record", created_by: @owner, meeting_date: Date.current)
    @minute.save_with_recipients!([@recipient.id])
    @legacy = MeetingMinute.create!(title: "Legacy private minutes", created_by: @owner)
    @minute.attachments.attach(io: StringIO.new("minutes file"), filename: "minutes.txt", content_type: "text/plain")
    @comment = @minute.comments.create!(body: "Follow-up", user: @owner)
    @comment.files.attach(io: StringIO.new("comment file"), filename: "comment.txt", content_type: "text/plain")
  end

  test "creator and recipients alone can list and open minutes" do
    sign_in @owner
    get meeting_minutes_path
    assert_response :success
    assert_includes response.body, @minute.title
    assert_includes response.body, @legacy.title

    sign_in @recipient
    get meeting_minutes_path
    assert_response :success
    assert_includes response.body, @minute.title
    refute_includes response.body, @legacy.title
    assert_nil @minute.shares.find_by!(user: @recipient).read_at
    get meeting_minute_path(@minute)
    assert_response :success
    assert @minute.shares.find_by!(user: @recipient).read_at
    get meeting_minute_path(@legacy)
    assert_response :not_found

    sign_in @other
    get meeting_minutes_path(q: @minute.title)
    assert_response :success
    assert_select "a.mm-record", count: 0
    get meeting_minute_path(@minute)
    assert_response :not_found

    sign_in @employee
    get meeting_minutes_path
    assert_response :forbidden
  end

  test "first read time survives a refresh and unchanged sharing" do
    share = @minute.shares.find_by!(user: @recipient)
    assert_nil share.read_at
    sign_in @recipient
    get meeting_minutes_path(filter: "unread")
    assert_response :success
    assert_nil share.reload.read_at
    get meeting_minute_path(@minute)
    assert_response :success
    first_read = share.reload.read_at
    assert_not_nil first_read
    get meeting_minute_path(@minute)
    assert_equal first_read, share.reload.read_at

    sign_in @owner
    patch update_sharing_meeting_minute_path(@minute),
      params: { meeting_minute: { shared_manager_ids: ["", @recipient.id, @other.id] } }
    assert_response :see_other
    assert_equal first_read, share.reload.read_at
    assert_nil @minute.shares.find_by!(user: @other).read_at
  end

  test "only creator can share and invalid recipient changes are rejected atomically" do
    sign_in @recipient
    patch update_sharing_meeting_minute_path(@minute),
      params: { meeting_minute: { shared_manager_ids: [@other.id] } }
    assert_response :forbidden

    sign_in @owner
    patch update_sharing_meeting_minute_path(@minute),
      params: { meeting_minute: { shared_manager_ids: [@employee.id] } }
    assert_response :see_other
    assert_equal [@recipient.id], @minute.shares.pluck(:user_id)

    patch update_sharing_meeting_minute_path(@minute),
      params: { meeting_minute: { shared_manager_ids: [""] } }
    assert_response :see_other
    assert_empty @minute.shares.reload

    sign_in @recipient
    get meeting_minute_path(@minute)
    assert_response :not_found
  end

  test "creation permits multiple managers and never accepts a nonmanager as a recipient" do
    sign_in @owner
    post meeting_minutes_path, params: { meeting_minute: {
      title: "Shared new meeting", shared_manager_ids: ["", @recipient.id, @other.id]
    } }
    assert_response :see_other
    created = MeetingMinute.find_by!(title: "Shared new meeting")
    assert_equal @owner.id, created.created_by_id
    assert_equal [@recipient.id, @other.id].sort, created.shares.pluck(:user_id).sort
    assert_difference "MeetingMinute.count", 0 do
      post meeting_minutes_path, params: { meeting_minute: {
        title: "Invalid sharing", shared_manager_ids: [@employee.id]
      } }
      assert_response :unprocessable_entity
    end
  end

  test "legacy minutes can be shared without changing their content and demoted managers lose access" do
    sign_in @owner
    patch update_sharing_meeting_minute_path(@legacy),
      params: { meeting_minute: { shared_manager_ids: ["", @recipient.id] } }
    assert_response :see_other
    assert_equal "Legacy private minutes", @legacy.reload.title

    sign_in @recipient
    get meeting_minute_path(@legacy)
    assert_response :success
    @recipient.update!(is_manager: false)
    get meeting_minute_path(@legacy)
    assert_response :forbidden

    @other.update!(role: "admin")
    sign_in @other
    get meeting_minute_path(@legacy)
    assert_response :not_found
  end

  test "comments and both attachment routes enforce the same access rules" do
    file_path = meeting_minute_attachment_path(@minute, @minute.attachments.first.id)
    comment_file_path = meeting_minute_comment_attachment_path(@minute, @comment.id, @comment.files.first.id)
    sign_in @other
    get file_path
    assert_response :not_found
    get comment_file_path
    assert_response :not_found
    get new_meeting_minute_comment_path(@minute)
    assert_response :not_found
    assert_difference "Comment.count", 0 do
      post meeting_minute_comments_path(@minute), params: { comment: { body: "Blocked" } }
      assert_response :not_found
    end

    sign_in @recipient
    get file_path
    assert_response :success
    assert_equal "minutes file", response.body
    get comment_file_path
    assert_response :success
    assert_equal "comment file", response.body
    assert_difference "Comment.count", 1 do
      post meeting_minute_comments_path(@minute), params: { comment: { body: "Allowed reply" } }
      assert_response :see_other
    end
    assert_equal @recipient.id, @minute.comments.find_by!(body: "Allowed reply").user_id
    assert_difference "Comment.count", 0 do
      post meeting_minute_comments_path(@minute), params: { comment: { body: " " } }
      assert_response :see_other
    end

    sign_in @owner
    patch update_sharing_meeting_minute_path(@minute),
      params: { meeting_minute: { shared_manager_ids: [""] } }
    sign_in @recipient
    get file_path
    assert_response :not_found
    get comment_file_path
    assert_response :not_found
    post meeting_minute_comments_path(@minute), params: { comment: { body: "Revoked" } }
    assert_response :not_found
  end

  private

  def create_user(label, manager: true)
    User.create!(first_name: label, last_name: "Test", email: "#{label}-#{SecureRandom.hex(5)}@example.test",
                 password: "test-password-123", role: "sales", is_manager: manager)
  end
end
