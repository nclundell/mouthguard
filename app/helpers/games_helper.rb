module GamesHelper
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
