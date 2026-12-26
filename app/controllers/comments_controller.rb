# app/controllers/comments_controller.rb
class CommentsController < ApplicationController
  before_action :authenticate_user!
  before_action :set_commentable
  before_action :set_comment, only: %i[show edit update destroy]

  def index
    @comments = @commentable.comments
  end

  def new
    @comment = @commentable.comments.new
    if @commentable.is_a?(MeetingMinute) && request.format.html?
      redirect_to meeting_minute_path(@commentable)
    end
  end

  def create
    @comment = @commentable.comments.new(comment_params)
    @comment.user = current_user
    return create_meeting_minute_comment if @commentable.is_a?(MeetingMinute)
    @commentable.star_message!(current_user) if @check == true

    respond_to do |format|
      if @comment.save
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.prepend('comment_items', partial: 'comments/comment', locals: { comment: @comment }),
            turbo_stream.update('notices', partial: 'shared/notices', locals: { notice: 'Comment was successfully created.' })
          ]
        end
      else
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.replace('remote_modal', partial: 'shared/turbo_modal', locals: { form_partial: 'comments/form', modal_title: 'Create New Comment' }),
            turbo_stream.update('notices', partial: 'shared/notices', locals: { alert: 'Error creating comment.' })
          ]
        end
      end
    end
  end


  def show
  end

  def edit
  end


  private

  def create_meeting_minute_comment
    if @comment.body.blank? && !@comment.files.attached?
      @comment.errors.add(:body, "Write a comment or attach a file.")
      saved = false
    else
      saved = @comment.save
    end
    respond_to do |format|
      if saved
        format.turbo_stream do
          render turbo_stream: [
            turbo_stream.prepend('comment_items', partial: 'meeting_minutes/comment', locals: { comment: @comment }),
            turbo_stream.remove('meeting_minutes_empty_comments'),
            turbo_stream.update('remote_modal', ''),
            turbo_stream.update('notices', partial: 'shared/notices', locals: { notice: 'Comment was successfully created.' })
          ]
        end
        format.html do
          redirect_to meeting_minute_path(@commentable), notice: 'Comment was successfully created.', status: :see_other
        end
      else
        format.turbo_stream do
          render turbo_stream: turbo_stream.replace('remote_modal', partial: 'shared/turbo_modal', locals: { form_partial: 'comments/form', modal_title: 'Create new comment' }), status: :unprocessable_entity
        end
        format.html do
          redirect_to meeting_minute_path(@commentable), alert: 'Unable to save comment.', status: :see_other
        end
      end
    end
  end

  def set_commentable
    if params[:meeting_minute_id]
      return head :forbidden unless current_user.is_manager == true

      response.headers['Cache-Control'] = 'private, no-store'
      @commentable = MeetingMinute.visible_to(current_user).find_by(id: params[:meeting_minute_id])
      return head :not_found unless @commentable
      @check = false
    elsif params[:payment_order_id]
      @commentable = PaymentOrder.find(params[:payment_order_id])
      @check = false
    elsif params[:client_id]
      @commentable = Client.find(params[:client_id])
      @check = false
    elsif params[:experience_id]
      @commentable = Experience.find(params[:experience_id])
      @check = false
    elsif params[:report_id]
      @commentable = Report.find(params[:report_id])
      @check = false
    elsif params[:xtransfer_id]
      @commentable = Xtransfer.find(params[:xtransfer_id])
      @check = false
    elsif params[:message_id]
      @commentable = Message.find(params[:message_id])
      @check = true
    end
  end

  def set_comment
    if @commentable.is_a?(MeetingMinute)
      @comment = @commentable.comments.find(params[:id])
    else
      @comment = Comment.find(params[:id])
      # The application has generic comment routes. Never let those routes
      # expose a private meeting comment through a different parent or URL.
      head :forbidden if @comment.commentable_type == 'MeetingMinute'
    end
  end

  def comment_params
    params.require(:comment).permit(:body, files: [])
  end
end
