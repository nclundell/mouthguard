class MentionUsersController < ApplicationController
  def index
    query = params[:q].to_s.strip.downcase.delete_prefix("@")[0, 50]
    render json: suggestions(search_users(query))
  end

  private

  def search_users(query)
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    User.where("LOWER(SUBSTR(email_address, 1, INSTR(email_address, '@') - 1)) LIKE :q ESCAPE '\\' OR LOWER(display_name) LIKE :q ESCAPE '\\' OR LOWER(first_name) LIKE :q ESCAPE '\\' OR LOWER(last_name) LIKE :q ESCAPE '\\'", q: pattern).order(:id).limit(10)
  end

  def suggestions(users)
    users.map do |user|
      { id: user.id, handle: user.mention_handle, name: user.mention_name,
        avatar_url: (url_for(user.avatar) if user.avatar.attached?) }
    end
  end
end
