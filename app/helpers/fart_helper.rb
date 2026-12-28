# frozen_string_literal: true

module FartHelper
  def fart_url(project)
    return unless project.hardware?

    repo = ProjectChecks::RepoLink.github_repo(project.repo_url)
    "https://fart.hackclub.com/#{repo.full_name}" if repo
  end
end
