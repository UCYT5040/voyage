# frozen_string_literal: true

require "application_system_test_case"

class ProfileProjectPreviewTest < ApplicationSystemTestCase
  test "the project preview fills one row so the comments keep their room on a desktop screen" do
    owner = create_veteran(name: "Xuan", username: "xuan")
    4.times { |n| create_project(user: owner, title: "Project #{n}", description: "A description long enough to wrap onto two lines of the card.") }
    sign_in_as(owner)
    FileUtils.mkdir_p(Rails.root.join("tmp/screenshots"))

    [ [ 1024, 700 ], [ 1280, 720 ], [ 1440, 900 ], [ 1720, 1000 ], [ 1920, 1080 ], [ 2560, 1440 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      visit profile_path("xuan")
      assert_selector "h3.ship-card__title", minimum: 2

      sizes = page.evaluate_script(<<~JS)
        (() => {
          const cards = [...document.querySelectorAll(".profile__section--cards .ship-card")].filter((card) => card.offsetWidth)
          const grid = document.querySelector(".profile__section--cards .collection")
          return {
            shown: cards.length,
            projects: cards.filter((card) => !card.matches(".ship-card--next")).length,
            columns: getComputedStyle(grid).gridTemplateColumns.split(" ").length,
            seeAll: document.querySelector(".profile-preview .profile__more").offsetWidth > 0,
            rows: new Set(cards.map((card) => Math.round(card.getBoundingClientRect().top))).size,
            comments: document.querySelector(".dock").getBoundingClientRect().top -
              document.querySelector("#comments").getBoundingClientRect().top
          }
        })()
      JS
      page.save_screenshot(Rails.root.join("tmp/screenshots/profile_preview_#{width}x#{height}.png").to_s)

      assert_equal 1, sizes["rows"], "project cards fit one row at #{width}x#{height}"
      assert_equal [ sizes["columns"], 5 ].min, sizes["shown"], "project cards fill the row at #{width}x#{height}"
      assert_equal sizes["projects"] < 4, sizes["seeAll"], "See all shows only when a project is left out at #{width}x#{height}"
      assert_operator sizes["comments"], :>=, 100, "comments shown above the dock at #{width}x#{height}"
    end
  end
end
