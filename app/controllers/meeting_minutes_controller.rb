class MeetingMinutesController < ApplicationController
  before_action :authenticate_user!
  before_action :require_manager!
  before_action :prevent_caching
  before_action :set_meeting_minute, only: %i[show update_sharing download_attachment download_comment_attachment]
  before_action :require_creator!, only: :update_sharing

  def index
    @query = params[:q].to_s.strip
    @sort = %w[newest oldest created].include?(params[:sort]) ? params[:sort] : "newest"
    @per_page = %w[10 20 50].include?(params[:per_page]) ? params[:per_page].to_i : 20

    visible = MeetingMinute.visible_to(current_user)
    @filter = %w[all mine shared unread].include?(params[:filter]) ? params[:filter] : "all"
    @total_count = visible.count
    @mine_count = visible.where(created_by_id: current_user.id).count
    @shared_count = visible.shared_with(current_user).count
    @unread_count = visible.unread_for(current_user).count
    scope = case @filter
            when "mine" then visible.where(created_by_id: current_user.id)
            when "shared" then visible.shared_with(current_user)
            when "unread" then visible.unread_for(current_user)
            else visible
            end
    if @query.present?
      term = "%#{MeetingMinute.sanitize_sql_like(@query.downcase)}%"
      scope = scope.where(
        "LOWER(COALESCE(meeting_minutes.title, '')) LIKE :term OR LOWER(COALESCE(meeting_minutes.participants, '')) LIKE :term",
        term: term
      )
    end

    @filtered_count = scope.count
    scope = case @sort
            when "oldest"
              scope.order(Arel.sql("CASE WHEN meeting_minutes.meeting_date IS NULL THEN 1 ELSE 0 END ASC"), meeting_date: :asc, id: :asc)
            when "created"
              scope.order(created_at: :desc, id: :desc)
            else
              scope.order(Arel.sql("CASE WHEN meeting_minutes.meeting_date IS NULL THEN 1 ELSE 0 END ASC"), meeting_date: :desc, id: :desc)
            end

    @meeting_minutes = scope.includes(:created_by, shares: :user).with_attached_attachments
                            .page(params[:page]).per(@per_page)
    @comment_counts = Comment.where(commentable_type: "MeetingMinute",
      commentable_id: @meeting_minutes.map(&:id)).group(:commentable_id).count
  end

  def show
    @meeting_minute.mark_read_by!(current_user)
    @shares = @meeting_minute.shares.includes(:user).order(:created_at, :id)
    @share_managers = share_managers if @meeting_minute.owned_by?(current_user)
    @comments = @meeting_minute.comments.includes(:user).with_attached_files
                               .order(created_at: :desc, id: :desc)
  end

  def new
    @meeting_minute = MeetingMinute.new
    @share_managers = share_managers
    @selected_manager_ids = []
  end

  def create
    permitted = meeting_minute_params
    @selected_manager_ids = Array(permitted.delete(:shared_manager_ids)).map(&:to_s)
    @meeting_minute = MeetingMinute.new(permitted)
    @meeting_minute.created_by = current_user
    @meeting_minute.save_with_recipients!(@selected_manager_ids)
    redirect_to meeting_minute_path(@meeting_minute), notice: "Meeting minutes saved.", status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    @meeting_minute.errors.add(:base, error.record.errors.full_messages.to_sentence) unless error.record == @meeting_minute
    @share_managers = share_managers
    render :new, status: :unprocessable_entity
  end

  def update_sharing
    permitted = params.require(:meeting_minute).permit(shared_manager_ids: [])
    return head :bad_request unless permitted.key?(:shared_manager_ids)

    @meeting_minute.save_with_recipients!(permitted[:shared_manager_ids])
    redirect_to meeting_minute_path(@meeting_minute, anchor: "meeting-sharing"), notice: "Sharing updated.", status: :see_other
  rescue ActiveRecord::RecordInvalid => error
    redirect_to meeting_minute_path(@meeting_minute, anchor: "meeting-sharing"),
                alert: error.record.errors.full_messages.to_sentence, status: :see_other
  end

  # Do not expose public signed blob links for manager-only records.
  def download_attachment
    attachment = @meeting_minute.attachments.find(params[:attachment_id])
    stream_attachment(attachment)
  end

  def download_comment_attachment
    comment = @meeting_minute.comments.find(params[:comment_id])
    attachment = comment.files.find(params[:attachment_id])
    stream_attachment(attachment)
  end

  private

  def require_manager!
    head :forbidden unless current_user.is_manager == true
  end

  def prevent_caching
    response.headers["Cache-Control"] = "private, no-store"
  end

  def set_meeting_minute
    @meeting_minute = MeetingMinute.visible_to(current_user).find_by(id: params[:meeting_minute_id] || params[:id])
    head :not_found unless @meeting_minute
  end

  def require_creator!
    head :forbidden unless @meeting_minute.owned_by?(current_user)
  end

  def share_managers
    User.where(is_manager: true).where.not(id: current_user.id).by_name
  end

  def meeting_minute_params
    params.fetch(:meeting_minute, ActionController::Parameters.new)
          .permit(:meeting_date, :title, :participants, attachments: [], shared_manager_ids: [])
  end

  # Stream storage chunks through this authenticated endpoint rather than
  # redirecting to a transferable Active Storage URL or reading the whole file.
  def stream_attachment(attachment)
    blob = attachment.blob
    response.headers["Content-Type"] = "application/octet-stream"
    response.headers["Content-Disposition"] = ActionDispatch::Http::ContentDisposition.format(
      disposition: "attachment", filename: blob.filename.to_s
    )
    response.headers["Content-Length"] = blob.byte_size.to_s
    response.headers["X-Content-Type-Options"] = "nosniff"
    self.response_body = Enumerator.new do |stream|
      blob.download { |chunk| stream << chunk }
    end
  end
end
