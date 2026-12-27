# frozen_string_literal: true

require "application_system_test_case"

class CampaignTrailSystemTest < ApplicationSystemTestCase
  setup do
    Flipper.enable(:island_view)
    @campaign = Campaign.create!(region_id: 1, title: "The Kiverian Road", description: "A road with a fork.",
                                 badge_name: "Roadwalker", badge_glyph: "⚑", gem_reward: 2)
    @low = @campaign.paths.create!(name: "The low road", description: "One devlog.", position: 1)
    @high = @campaign.paths.create!(name: "The high road", description: "Two devlogs.", position: 2)
    @first = @campaign.steps.create!(position: 1, kind: :ship_project, descriptor: "Ship a project")
    @campaign.steps.create!(position: 2, kind: :write_devlogs, descriptor: "Write a devlog", path: @low, gems: 2)
    @counted = @campaign.steps.create!(position: 3, kind: :write_devlogs, descriptor: "Write three devlogs",
                                       path: @high, gems: 1, requirement: 3)
    @campaign.steps.create!(position: 4, kind: :ship_project, descriptor: "Ship again")
    item = ShopItem.create!(name: "Road patch", status: :hidden)
    item.image.attach(screenshot_upload)
    item.save!
    @campaign.update!(reward_item: item)
    assert @campaign.publish!, @campaign.errors.full_messages.to_sentence

    @user = create_user(username: "bramric")
    @enrollment = CampaignEnrollment.start!(user: @user, campaign: @campaign)
    page.driver.browser.manage.window.resize_to(1280, 800)
  end

  test "other voyagers stand on their stops and the fork shows the selected path's tag" do
    2.times { |i| CampaignEnrollment.start!(user: create_user(username: "other#{i}"), campaign: @campaign) }
    @enrollment.step_completions.create!(campaign_step: @first)

    sign_in_as @user
    visit "/map/1"
    trail = find(".map-trail-frame[data-region='1']")
    first = trail.find(".map-trail__node[data-trail-index='#{@first.id}']")
    assert_equal 2, first.all(".map-trail__crowd img", visible: :all).size
    assert_match "2 other players are here", first["aria-label"]

    low = trail.find(".map-trail__fork-tag")
    assert_equal "The low road", low.find(".map-trail__fork-name").text
    assert_includes low.text, "+2 gems"
    find(".map-panel[data-region='1'] label.campaign-fork__reply", text: "The high road").click
    assert_equal "The high road", trail.find(".map-trail__fork-tag").find(".map-trail__fork-name").text
    screenshot "campaign-trail-fork"
  end

  test "avatars and the path tag don't cover other stops" do
    ferris = Campaign.create!(region_id: 5, title: "Lost and found", description: "Nine stops close together.",
                              badge_name: "Finder", badge_glyph: "F")
    shared = %i[follow_user save_shop_item leave_guestbook_sticker].each_with_index.map do |kind, index|
      ferris.steps.create!(position: index + 1, kind: kind, descriptor: "Shared step #{index + 1}")
    end
    paths = [ "Write back to Mister Anchovy", "Ask around the arcade" ].each_with_index.map do |name, index|
      ferris.paths.create!(name: name, description: "A path.", position: index + 1)
    end
    paths.each_with_index do |path, index|
      %i[like_devlog ship_project comment_on_project follow_project write_devlogs].each_with_index do |kind, offset|
        ferris.steps.create!(position: 4 + (index * 5) + offset, kind: kind, descriptor: "Path step #{offset + 1}", path: path)
      end
    end
    ferris.update!(reward_item: @campaign.reward_item)
    assert ferris.publish!, ferris.errors.full_messages.to_sentence
    @enrollment.update!(status: :completed)
    CampaignEnrollment.start!(user: @user, campaign: ferris)
    12.times do |i|
      other = create_user(username: "other#{i}")
      CampaignEnrollment.create!(user: other, campaign: @campaign, started_at: 1.day.ago, status: :completed)
      enrollment = CampaignEnrollment.start!(user: other, campaign: ferris)
      shared.first(i % 3).each { |step| enrollment.step_completions.create!(campaign_step: step) }
    end

    sign_in_as @user
    visit "/map/5"
    assert_selector ".map-trail-frame[data-region='5'] .map-trail__crowd", count: 3
    assert_selector ".island-view.island-view--on", wait: 30
    screenshot "campaign-trail-labels"
    covered = page.evaluate_script(<<~JS)
      (() => {
        const trail = document.querySelector(".map-trail-frame[data-region='5']")
        const parts = [...trail.querySelectorAll(".map-trail__node, .map-trail__fork-tag, .map-trail__crowd")].filter((el) => el.offsetWidth)
        const isStop = (el) => el.matches(".map-trail__node")
        const area = (el) => el.offsetWidth * el.offsetHeight
        // Stops are ellipses, so a label may touch the corner of a stop's box without covering the stop.
        const hit = (a, b) => {
          const p = a.getBoundingClientRect(), q = b.getBoundingClientRect()
          const w = Math.min(p.right, q.right) - Math.max(p.left, q.left), h = Math.min(p.bottom, q.bottom) - Math.max(p.top, q.top)
          return w > 0 && h > 0 && w * h > 0.15 * Math.min(area(a), area(b))
        }
        return parts.flatMap((a, i) => parts.slice(i + 1).filter((b) => !a.contains(b) && !(isStop(a) && isStop(b)) && hit(a, b)).map((b) => `${a.className} / ${b.className}`))
      })()
    JS
    assert_empty covered
  end

  test "a counted step shows its progress on the stop" do
    @enrollment.step_completions.create!(campaign_step: @first)
    assert @enrollment.reload.choose_path!(@high)
    @enrollment.step_actions.create!(campaign_step: @counted, kind: @counted.kind, subject: create_shipped_project(user: @user))

    sign_in_as @user
    visit "/map/1"
    node = find(".map-trail-frame[data-region='1'] .map-trail__node[data-trail-index='#{@counted.id}']")
    assert_equal "1/3", node.find(".map-trail__count", visible: :all).text(:all)
    assert_match "1 of 3 done", node["aria-label"]
    screenshot "campaign-trail-counted"
  end

  test "a step finished since the last visit pulses and the voyager walks to the next stop" do
    @enrollment.step_completions.create!(campaign_step: @first)
    assert @enrollment.reload.choose_path!(@high)
    sign_in_as @user
    visit "/map/1"
    assert_selector ".island-view.island-view--on", wait: 30
    assert_no_selector ".map-trail__node--fresh", visible: :all

    @enrollment.step_completions.create!(campaign_step: @counted)
    visit "/map/1"
    assert_selector ".island-view.island-view--on", wait: 30
    assert_selector ".map-trail__node--fresh[data-trail-index='#{@counted.id}']"
    assert eventually(timeout: 5) { page.evaluate_script("document.querySelector('.island-view__marker').hidden === false") },
           "the voyager didn't start walking"
    screenshot "campaign-trail-progress-walk"

    visit "/map/1"
    assert_selector ".island-view.island-view--on", wait: 30
    assert_no_selector ".map-trail__node--fresh", visible: :all
  end
end
