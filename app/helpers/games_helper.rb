module GamesHelper
  def game_card_status(game)
    return "final" if game.completed? || game.status == "completed"
    return "live" if game.status == "in_progress"

    "upcoming"
  end

  def game_card_status_label(game)
    case game_card_status(game)
    when "final" then "Final"
    when "live" then game_card_live_label(game)
    end
  end

  def game_card_status_text_class(game)
    case game_card_status(game)
    when "final" then "text-neutral-600 dark:text-neutral-300"
    when "live" then "text-pine-700 dark:text-pine-400"
    end
  end

  def game_card_live_label(game)
    ([ "Live" ] + game_period_status_parts(game.period, clock: game.clock)).join(" · ")
  end

  def game_card_title(game)
    game.notes.presence || "Game"
  end

  def game_card_data(game, featured: false)
    {
      games_filter_target: "gameCard",
      scoreboard_status: game_card_status(game),
      scoreboard_kickoff: game_card_kickoff(game),
      bowl_title: game_card_title(game),
      home_team_id: game.home_id,
      away_team_id: game.away_id,
      home_team_school: game.home&.school.presence || "Team",
      away_team_school: game.away&.school.presence || "Team",
      home_team_conference: game.home&.conference.presence || "",
      away_team_conference: game.away&.conference.presence || "",
      **(featured ? { featured: true } : {})
    }
  end

  def game_card_teams(game)
    [ [ game.away, true ], [ game.home, false ] ]
  end

  def game_card_team_name(team)
    team&.school.presence || "TBD"
  end

  def game_card_scored?(game)
    !game.away_points.nil? || !game.home_points.nil?
  end

  def game_card_grid_class(game)
    game_card_scored?(game) ? "grid-cols-[minmax(0,1fr)_auto_minmax(0,1fr)] gap-2" : "grid-cols-2 gap-4"
  end

  def game_card_scoreline(game)
    return unless game_card_scored?(game)

    [ game.away_points, game.home_points ].map { |points| points.nil? ? "–" : points }.join(" – ")
  end

  def game_card_logo_variants(team, size_classes: "size-10")
    logos = Array(team&.logos).select { |url| url.is_a?(String) && url.present? }
    return [] if logos.empty?

    logo = logos.find { |url| url.include?("/logos/") } || logos.first
    dark_logo = logos.find { |url| url == logo.sub("/logos/", "/logos-dark/") } if logo.include?("/logos/")
    variants = [ [ logo, "#{size_classes} object-contain #{'block dark:hidden' if dark_logo}" ] ]
    variants << [ dark_logo, "hidden #{size_classes} object-contain dark:block" ] if dark_logo
    variants
  end

  def game_card_kickoff(game)
    game.start&.iso8601
  end

  def game_card_kickoff_label(game)
    game.start ? game.start.strftime("%b %-d, %Y at %-I:%M %p") : "Kickoff TBD"
  end

  def game_tv_label(game)
    channels = game.tv.to_s.split(/[,|]/).map(&:strip).reject { |channel| channel.casecmp?("ERADM") || channel.empty? }
    channels.join(", ").presence
  end

  def game_card_tv(game)
    game_tv_label(game) || "TBD"
  end

  def game_period_label(period)
    value = period.to_s.strip
    return if value.empty?

    case value
    when "1", "2", "3", "4"
      [ "1st Quarter", "2nd Quarter", "3rd Quarter", "4th Quarter" ][value.to_i - 1]
    when "5", /\AOT\z/i
      "Overtime"
    when /\AHalf\z/i
      "Halftime"
    when /\A(?:[6-9]|[1-9]\d+)\z/
      "#{value.to_i - 4}OT"
    else
      value
    end
  end

  def game_period_status_label(period, clock:)
    return "Halftime" if period.to_s.strip == "2" && /\A0{1,2}:00\z/.match?(clock.to_s.strip)

    game_period_label(period)
  end

  def game_period_status_parts(period, clock:)
    label = game_period_status_label(period, clock: clock)
    return [ "Halftime" ] if label == "Halftime"

    [ label, clock.presence ].compact
  end
end
