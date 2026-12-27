# frozen_string_literal: true

require "application_system_test_case"

class CircuitLeaderSystemTest < ApplicationSystemTestCase
  test "the leader renames the circuit from the members tab" do
    ada = connected_user(name: "Ada", username: "ada")
    bex = connected_user(name: "Bex", username: "bex")
    circuit = create_circuit(ada, bex)
    sign_in_as(ada)
    page.execute_script("localStorage.setItem('keep:transitions', 'off')")

    visit circuit_path
    find("[role=tab]", text: "Members").click
    screenshot "circuit-leader-members"

    find("summary", text: "Rename circuit").click
    fill_in "Circuit name", with: "The Early Shift"
    screenshot "circuit-leader-rename-open"
    click_on "Rename", exact: true

    assert_text "Renamed your circuit to The Early Shift."
    assert_equal "The Early Shift", circuit.reload.name
    screenshot "circuit-leader-renamed"
  end
end
