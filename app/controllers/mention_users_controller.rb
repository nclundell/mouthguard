class MentionUsersController < ApplicationController
  def index
    query = params[:q].to_s.strip.downcase.delete_prefix("@")[0, 50]
    results = "all".start_with?(query) ? [ { id: "all", handle: "all", name: "@all", avatar_url: nil } ] : []
    results << { id: "here", handle: "here", name: "@here", avatar_url: nil } if "here".start_with?(query)
    render json: results + suggestions(search_users(query).limit(10 - results.size))
  end

  private

  def search_users(query)
    pattern = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
    User.where("LOWER(SUBSTR(email_address, 1, INSTR(email_address, '@') - 1)) LIKE :q ESCAPE '\\' OR LOWER(display_name) LIKE :q ESCAPE '\\' OR LOWER(first_name) LIKE :q ESCAPE '\\' OR LOWER(last_name) LIKE :q ESCAPE '\\'", q: pattern).order(:id)
  end

  def suggestions(users)
    users.map do |user|
      { id: user.id, handle: user.mention_handle, name: user.mention_name,
        avatar_url: (url_for(user.avatar) if user.avatar.attached?) }
    end
  end
end
