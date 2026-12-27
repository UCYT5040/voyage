# frozen_string_literal: true

require "test_helper"

# Ways leadership could go wrong: nobody or the wrong member taking over when the leader leaves, is removed or is
# suspended; an old leader taking it back by rejoining; a member who isn't the leader renaming the circuit; a sole
# member having no way to rename; or a blank or overlong name being saved.
class CircuitLeaderTest < ActionDispatch::IntegrationTest
  setup do
    travel_to Time.utc(2026, 12, 16, 12)
    @ada = connected_user(name: "Ada", username: "ada")
    @bex = connected_user(name: "Bex", username: "bex")
    @cy = connected_user(name: "Cy", username: "cy")
    @circuit = create_circuit(@ada, @bex, @cy)
    @circuit.current_week!
  end

  test "the second member leads and can rename once the leader leaves, and a returning leader doesn't take over" do
    sign_in_as @bex
    rename "Bex's Shift"
    assert_equal "Only the leader can rename this circuit.", flash[:alert]
    assert_equal "The Night Shift", @circuit.reload.name

    sign_in_as @ada
    assert_leader_on_page "ada", can_rename: true
    delete circuit_path
    travel 1.minute
    post join_circuit_path, params: { code: @circuit.join_code }
    assert_leader_on_page "bex", can_rename: false
    rename "Ada's Shift"
    assert_equal "Only the leader can rename this circuit.", flash[:alert]

    sign_in_as @bex
    assert_leader_on_page "bex", can_rename: true
    rename "  Bex's Shift  "
    assert_equal "Renamed your circuit to Bex's Shift.", flash[:notice]
    assert_equal "Bex's Shift", @circuit.reload.name

    get overview_path(book: "circuit")
    assert_select ".circuit-sky__title", text: "Bex's Shift"
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))
    File.write(Rails.root.join("tmp/screenshots/circuit_leader_renamed.html"), response.body)
  end

  test "a removed or suspended leader is replaced by the next member" do
    monday = CircuitWeek.current_starts_on
    [ 14, 7 ].each do |days|
      week = @circuit.weeks.create!(starts_on: monday - days, status: :missed)
      { @ada => 0, @bex => 18_000, @cy => 18_000 }.each { |user, seconds| week.members.create!(user: user, logged_seconds: seconds) }
    end
    sign_in_as @bex
    post circuit_removals_path, params: { user_id: @ada.id }
    assert_leader_on_page "bex", can_rename: true

    @bex.suspend!
    sign_in_as @cy
    rename "Cy's Shift"
    assert_equal "Cy's Shift", @circuit.reload.name
  end

  test "the last member left can rename from the invite tab" do
    @circuit.leave!(@ada)
    @circuit.leave!(@bex)
    sign_in_as @cy

    get overview_path(book: "circuit")
    assert_select "#circuit-panel-invite form[action='#{circuit_path}'] input[name='circuit[name]'][value='The Night Shift']"
    rename "Solo Shift"
    assert_equal "Solo Shift", @circuit.reload.name
  end

  test "blank and overlong names, and people outside a circuit, are refused" do
    sign_in_as @ada
    [ "   ", "a" * 61 ].each do |name|
      rename name
      assert_match(/\AName /, flash[:alert])
      assert_equal "The Night Shift", @circuit.reload.name
    end

    sign_in_as connected_user(name: "Dee", username: "dee")
    rename "Dee's Shift"
    assert_equal "You're not in a circuit.", flash[:alert]
    assert_equal "The Night Shift", @circuit.reload.name
  end

  private

  def rename(name) = patch(circuit_path, params: { circuit: { name: name } })

  def assert_leader_on_page(username, can_rename:)
    get overview_path(book: "circuit")
    assert_select ".circuit-members__row", text: /Leader/, count: 1
    assert_select ".circuit-members__row[data-member='#{username}']", text: /Leader/
    assert_select "#circuit-panel-members input[name='circuit[name]']", count: can_rename ? 1 : 0
  end
end
