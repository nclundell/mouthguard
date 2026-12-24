class MyPicksController < ApplicationController
  def index
    user = Current.user
    user.seed_picks

    @picks = user.picks.open + user.picks.locked
  end

  def update
    pick = Current.user.picks.open.merge(Game.current).find(params[:id])

    if pick.update(team_id: params[:team_id])
      respond_to do |format|
        format.turbo_stream { render turbo_stream: turbo_stream.replace(pick, partial: "my_picks/pick_card", locals: { pick: pick }) }
        format.html { redirect_to my_picks_path }
      end
    else
      head :unprocessable_entity
    end
  end
end
