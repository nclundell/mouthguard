require "test_helper"

class UserRankingServiceTest < ActiveSupport::TestCase
  def game(season: Current.season, start: 1.day.from_now)
    Game.create!(cfbd_id: SecureRandom.random_number(1_000_000_000), season: season, start: start)
  end

  def pick(user, game, team_id: nil, correct: nil)
    Pick.create!(user: user, game: game, team_id: team_id, correct: correct)
  end

  test "sorts scores with competition ranks and includes users without picks" do
    alice, bob = users(:one), users(:two)
    alice.update!(display_name: "alice")
    bob.update!(display_name: "Bob")
    charlie = User.create!(email_address: "charlie@example.com", password: "password", first_name: "Charlie", last_name: "Example", display_name: "Charlie")
    first = game(start: 1.day.ago)
    second = game(start: 1.day.ago)
    pick(alice, first, correct: true)
    pick(bob, second, correct: true)
    pick(charlie, game(season: Current.season - 1, start: 1.day.ago), correct: true)

    ranked_users = UserRankingService.call
    assert_equal [ :user_id, :score, :rank, :status ], ranked_users.first.keys
    assert_equal [ alice.id, bob.id, charlie.id ], ranked_users.map { |ranked_user| ranked_user[:user_id] }
    assert_equal [ 1, 1, 3 ], ranked_users.map { |ranked_user| ranked_user[:rank] }
    assert_equal [ 1, 1, 0 ], ranked_users.map { |ranked_user| ranked_user[:score] }
    assert_equal [ "winner", "winner", "eliminated" ], ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "zero-score users remain tied contenders" do
    first, second = users(:one), users(:two)
    pick(first, game(season: Current.season - 1, start: 1.day.ago), correct: true)

    ranked_users = UserRankingService.call

    assert_equal [ first.id, second.id ].sort, ranked_users.map { |ranked_user| ranked_user[:user_id] }.sort
    assert_equal [ 0, 0 ], ranked_users.map { |ranked_user| ranked_user[:score] }
    assert_equal [ 1, 1 ], ranked_users.map { |ranked_user| ranked_user[:rank] }
    assert_equal [ "can_win" ] * 2, ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "explicit season scopes scores and open pick viability" do
    leader, challenger = users(:one), users(:two)
    other_season = Current.season - 1
    pick(leader, game(season: other_season, start: 1.day.ago), correct: true)
    2.times { pick(challenger, game(start: 1.day.ago), correct: true) }

    team = Team.create!(cfbd_id: 91_005)
    2.times do
      match = game(season: other_season)
      match.update_columns(home_id: team.id)
      pick(challenger, match, team_id: team.id)
    end
    current_match = game
    current_match.update_columns(home_id: team.id)
    pick(leader, current_match, team_id: team.id)

    ranked_users = UserRankingService.call(season: other_season)

    assert_equal [ leader.id, challenger.id ], ranked_users.map { |ranked_user| ranked_user[:user_id] }
    assert_equal [ 1, 0 ], ranked_users.map { |ranked_user| ranked_user[:score] }
    assert_equal [ 1, 2 ], ranked_users.map { |ranked_user| ranked_user[:rank] }
    assert_equal [ "can_win" ] * 2, ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "a sole positive-score contender is the winner" do
    leader, challenger = users(:one), users(:two)
    pick(leader, game(start: 1.day.ago), correct: true)

    ranked_users = UserRankingService.call

    assert_equal [ leader.id, challenger.id ], ranked_users.map { |ranked_user| ranked_user[:user_id] }
    assert_equal [ "winner", "eliminated" ], ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "a differing selected pick can tie the leader" do
    leader, challenger = users(:one), users(:two)
    pick(leader, game(start: 1.day.ago), correct: true)
    home = Team.create!(cfbd_id: 92_001)
    away = Team.create!(cfbd_id: 92_002)
    match = game
    match.update_columns(home_id: home.id, away_id: away.id)
    pick(leader, match, team_id: home.id)
    pick(challenger, match, team_id: away.id)

    assert_equal [ "can_win" ] * 2, UserRankingService.call.map { |row| row[:status] }
  end

  test "unselected open games leave a chance without making current picks viable" do
    leader, challenger = users(:one), users(:two)
    pick(leader, game(start: 1.day.ago), correct: true)
    game

    assert_equal [ "can_win", "requires_changes" ], UserRankingService.call.map { |row| row[:status] }
  end

  test "only open games in the requested season count toward a possible tie" do
    leader, challenger = users(:one), users(:two)
    2.times { pick(leader, game(start: 1.day.ago), correct: true) }
    game
    game(season: Current.season - 1)
    completed = game
    completed.update_columns(completed: true)

    assert_equal [ "winner", "eliminated" ], UserRankingService.call.map { |row| row[:status] }
  end

  test "a sole zero-score contender is the winner" do
    only_user = users(:one)
    User.where.not(id: only_user.id).delete_all

    ranked_users = UserRankingService.call

    assert_equal [ only_user.id ], ranked_users.map { |ranked_user| ranked_user[:user_id] }
    assert_equal [ 0 ], ranked_users.map { |ranked_user| ranked_user[:score] }
    assert_equal [ "winner" ], ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "no users means no winners" do
    User.delete_all

    assert_empty UserRankingService.call
  end

  test "tied leaders remain contenders while a lower-ranked player can still win" do
    first, second = users(:one), users(:two)
    third = User.create!(email_address: "third@example.com", password: "password",
                         first_name: "Third", last_name: "Player")
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)
    team = Team.create!(cfbd_id: 91_004)
    2.times do
      match = game
      match.update_columns(home_id: team.id)
      pick(third, match, team_id: team.id)
    end

    ranked_users = UserRankingService.call

    assert_equal [ 1, 1, 3 ], ranked_users.map { |ranked_user| ranked_user[:rank] }
    assert_equal [ "can_win" ] * 3, ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "tied positive-score leaders with different open picks can still break the tie" do
    first, second = users(:one), users(:two)
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)

    home = Team.create!(cfbd_id: 91_006)
    away = Team.create!(cfbd_id: 91_007)
    open_game = game
    open_game.update_columns(home_id: home.id, away_id: away.id)
    pick(first, open_game, team_id: home.id)
    pick(second, open_game, team_id: away.id)

    ranked_users = UserRankingService.call

    assert_equal [ first.id, second.id ].sort, ranked_users.map { |ranked_user| ranked_user[:user_id] }.sort
    assert_equal [ 1, 1 ], ranked_users.map { |ranked_user| ranked_user[:score] }
    assert_equal [ 1, 1 ], ranked_users.map { |ranked_user| ranked_user[:rank] }
    assert_equal [ "can_win" ] * 2, ranked_users.map { |ranked_user| ranked_user[:status] }
  end

  test "tied leaders with different open picks remain contenders when a lower-ranked user needs picks" do
    first, second = users(:one), users(:two)
    third = User.create!(email_address: "third@example.com", password: "password",
                         first_name: "Third", last_name: "Player")
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)

    home = Team.create!(cfbd_id: 91_011)
    away = Team.create!(cfbd_id: 91_012)
    open_game = game
    open_game.update_columns(home_id: home.id, away_id: away.id)
    pick(first, open_game, team_id: home.id)
    pick(second, open_game, team_id: away.id)

    rankings = UserRankingService.call.index_by { |ranked_user| ranked_user[:user_id] }

    assert_equal [ 1, 1, "can_win" ], rankings.fetch(first.id).values_at(:score, :rank, :status)
    assert_equal [ 1, 1, "can_win" ], rankings.fetch(second.id).values_at(:score, :rank, :status)
    assert_equal [ 0, 3, "requires_changes" ], rankings.fetch(third.id).values_at(:score, :rank, :status)
  end

  test "tied positive-score leaders with identical picks across open games are winners" do
    first, second = users(:one), users(:two)
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)
    team = Team.create!(cfbd_id: 91_010)
    selected_game = game
    selected_game.update_columns(home_id: team.id)
    pick(first, selected_game, team_id: team.id)
    pick(second, selected_game, team_id: team.id)
    unselected_game = game
    pick(first, unselected_game)
    pick(second, unselected_game)

    ranked_users = UserRankingService.call

    assert_equal [ 1, 1 ], ranked_users.map { |row| row[:rank] }
    assert_equal [ "winner", "winner" ], ranked_users.map { |row| row[:status] }
  end

  test "a user who needs picks prevents tied leaders from being declared winners" do
    first, second = users(:one), users(:two)
    third = User.create!(email_address: "pending@example.com", password: "password",
                         first_name: "Pending", last_name: "Player")
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)
    game

    rankings = UserRankingService.call.index_by { |row| row[:user_id] }
    assert_equal "can_win", rankings.fetch(first.id)[:status]
    assert_equal "can_win", rankings.fetch(second.id)[:status]
    assert_equal "requires_changes", rankings.fetch(third.id)[:status]
  end

  test "a missing pick differs from a selected pick for tied contenders" do
    first, second = users(:one), users(:two)
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)
    team = Team.create!(cfbd_id: 91_008)
    open_game = game
    open_game.update_columns(home_id: team.id)
    pick(second, open_game, team_id: team.id)

    assert_equal [ "can_win" ] * 2, UserRankingService.call.map { |row| row[:status] }
  end

  test "an eliminated user's different open pick does not prevent tied winners" do
    first, second = users(:one), users(:two)
    third = User.create!(email_address: "third@example.com", password: "password",
                         first_name: "Third", last_name: "Player")
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)
    pick(first, game(start: 1.day.ago), correct: true)
    pick(second, game(start: 1.day.ago), correct: true)
    team = Team.create!(cfbd_id: 91_009)
    open_game = game
    open_game.update_columns(home_id: team.id)
    pick(third, open_game, team_id: team.id)

    assert_equal [ "winner", "winner", "eliminated" ], UserRankingService.call.map { |row| row[:status] }
  end

  test "only selected differing picks in open current games make current picks viable" do
    leader, challenger = users(:one), users(:two)
    leader.update!(display_name: "Leader")
    challenger.update!(display_name: "Challenger")
    played = game(start: 1.day.ago)
    pick(leader, played, correct: true)
    pick(challenger, played, correct: false)
    home = Team.create!(cfbd_id: 91_001)
    away = Team.create!(cfbd_id: 91_002)
    future = game(start: nil)
    past = game(start: 1.day.ago)
    old = game(season: Current.season - 1)
    [ future, past, old ].each { |match| match.update_columns(home_id: home.id, away_id: away.id) }
    # A missing leader pick is safe and a selected challenger pick can still earn a point.
    pick(challenger, future, team_id: home.id)
    pick(challenger, past, team_id: home.id)
    pick(challenger, old, team_id: home.id)
    unselected = game(start: nil)
    unselected.update_columns(home_id: home.id, away_id: away.id)
    pick(challenger, unselected)

    assert_equal "can_win", UserRankingService.call.last[:status] # a tie is possible

    second = game
    second.update_columns(home_id: home.id, away_id: away.id)
    pick(leader, second, team_id: home.id)
    pick(challenger, second, team_id: away.id)
    ranked_users = UserRankingService.call
    assert_equal [ "can_win" ] * 2, ranked_users.map { |ranked_user| ranked_user[:status] }

    pick(leader, future, team_id: home.id)
    assert_equal [ "can_win" ] * 2, UserRankingService.call.map { |ranked_user| ranked_user[:status] }
  end

  test "completed games without a kickoff or with a future kickoff do not offer points" do
    leader, challenger = users(:one), users(:two)
    leader.update!(display_name: "Leader")
    challenger.update!(display_name: "Challenger")
    scored = game(start: 1.day.ago)
    pick(leader, scored, correct: true)
    pick(leader, game(start: 1.day.ago), correct: true)
    home = Team.create!(cfbd_id: 91_003)

    [ game(start: nil), game(start: 1.day.from_now) ].each_with_index do |match, index|
      match.update_columns(home_id: home.id, completed: index.zero?, status: index.zero? ? nil : "completed")
      pick(challenger, match, team_id: home.id)
    end

    open_game = game
    open_game.update_columns(home_id: home.id)
    pick(challenger, open_game, team_id: home.id)

    assert_equal "eliminated", UserRankingService.call.last[:status]
  end

  test "users without display names have a nonblank name and sort deterministically" do
    alice = users(:one)
    alice.update!(display_name: "Alice")
    email_only = User.create!(email_address: "private@example.com", password: "password", first_name: "Player", last_name: "Account")

    ranked_users = UserRankingService.call

    assert_equal [ alice.id, users(:two).id, email_only.id ], ranked_users.map { |ranked_user| ranked_user[:user_id] }
    users_by_id = User.where(id: ranked_users.map { |ranked_user| ranked_user[:user_id] }).index_by(&:id)
    assert_equal [ "Alice", "Player", "Player Account" ],
                 ranked_users.map { |ranked_user| users_by_id.fetch(ranked_user[:user_id]).name }
  end
end
