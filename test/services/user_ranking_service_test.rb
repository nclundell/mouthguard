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

    rows = UserRankingService.rank_users
    assert_equal [ :user, :score, :rank, :status ], rows.first.keys
    assert_equal [ alice, bob, charlie ], rows.map { |row| row[:user] }
    assert_equal [ 1, 1, 3 ], rows.map { |row| row[:rank] }
    assert_equal [ 1, 1, 0 ], rows.map { |row| row[:score] }
    assert_equal [ "Winner", "Winner", "Eliminated" ], rows.map { |row| row[:status] }
  end

  test "zero-score users remain tied contenders" do
    first, second = users(:one), users(:two)
    pick(first, game(season: Current.season - 1, start: 1.day.ago), correct: true)

    rows = UserRankingService.rank_users

    assert_equal [ first.id, second.id ].sort, rows.map { |row| row[:user].id }.sort
    assert_equal [ 0, 0 ], rows.map { |row| row[:score] }
    assert_equal [ 1, 1 ], rows.map { |row| row[:rank] }
    assert_equal [ "Can win", "Can win" ], rows.map { |row| row[:status] }
  end

  test "a sole positive-score contender is the winner" do
    leader, challenger = users(:one), users(:two)
    pick(leader, game(start: 1.day.ago), correct: true)

    rows = UserRankingService.rank_users

    assert_equal [ leader, challenger ], rows.map { |row| row[:user] }
    assert_equal [ "Winner", "Eliminated" ], rows.map { |row| row[:status] }
  end

  test "a sole zero-score contender is the winner" do
    only_user = users(:one)
    User.where.not(id: only_user.id).delete_all

    rows = UserRankingService.rank_users

    assert_equal [ only_user ], rows.map { |row| row[:user] }
    assert_equal [ 0 ], rows.map { |row| row[:score] }
    assert_equal [ "Winner" ], rows.map { |row| row[:status] }
  end

  test "no users means no winners" do
    User.delete_all

    assert_empty UserRankingService.rank_users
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

    rows = UserRankingService.rank_users

    assert_equal [ 1, 1, 3 ], rows.map { |row| row[:rank] }
    assert_equal [ "Can win", "Can win", "Can win" ], rows.map { |row| row[:status] }
  end

  test "only selected differing picks in open current games give a chance to pass the leader" do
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

    assert_equal "Eliminated", UserRankingService.rank_users.last[:status] # equal points cannot win

    second = game
    second.update_columns(home_id: home.id, away_id: away.id)
    pick(leader, second, team_id: home.id)
    pick(challenger, second, team_id: away.id)
    rows = UserRankingService.rank_users
    assert_equal [ "Can win", "Can win" ], rows.map { |row| row[:status] }

    pick(leader, future, team_id: home.id)
    assert_equal [ "Winner", "Eliminated" ], UserRankingService.rank_users.map { |row| row[:status] }
  end

  test "completed games without a kickoff or with a future kickoff do not offer points" do
    leader, challenger = users(:one), users(:two)
    leader.update!(display_name: "Leader")
    challenger.update!(display_name: "Challenger")
    scored = game(start: 1.day.ago)
    pick(leader, scored, correct: true)
    home = Team.create!(cfbd_id: 91_003)

    [ game(start: nil), game(start: 1.day.from_now) ].each_with_index do |match, index|
      match.update_columns(home_id: home.id, completed: index.zero?, status: index.zero? ? nil : "completed")
      pick(challenger, match, team_id: home.id)
    end

    open_game = game
    open_game.update_columns(home_id: home.id)
    pick(challenger, open_game, team_id: home.id)

    assert_equal "Eliminated", UserRankingService.rank_users.last[:status]
  end

  test "users without display names have a nonblank name and sort deterministically" do
    alice = users(:one)
    alice.update!(display_name: "Alice")
    email_only = User.create!(email_address: "private@example.com", password: "password", first_name: "Player", last_name: "Account")

    rows = UserRankingService.rank_users

    assert_equal [ alice, users(:two), email_only ], rows.map { |row| row[:user] }
    assert_equal [ "Alice", "Player", "Player Account" ], rows.map { |row| row[:user].name }
  end
end
