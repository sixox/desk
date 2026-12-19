class MissionsController < ApplicationController
  before_action :authenticate_user!
  def new
    @profile_calendar = params[:profile_calendar] == "1"
    @mission = current_user.missions.build(profile_calendar_times(profile_calendar_date))
  end

  def create
    @profile_calendar = params[:profile_calendar] == "1"
    @mission = current_user.missions.build(mission_params)

    if @mission.save
      redirect_to member_path(current_user, anchor: "attendance-calendar"), notice: "Mission created successfully.", status: :see_other
    else
      render :new, status: :unprocessable_entity
    end
  end

  private

  def mission_params
    params.require(:mission).permit(
      :start_at,
      :end_at,
      :mission_type,
      :description,
      :location,
      documents: []
      )
  end
end