# frozen_string_literal: true

source "https://rubygems.org/"

require_relative "config/canvas_rails_switcher"

gem "bundler", "~> 2.2"
gem "simply_versioned", path: "gems/plugins/simply_versioned"

# Dependabot follows literal eval_gemfile paths, not a directory glob.
eval_gemfile "Gemfile.d/_before.rb"
eval_gemfile "Gemfile.d/app.rb"
eval_gemfile "Gemfile.d/app_server.rb"
eval_gemfile "Gemfile.d/development.rb"
eval_gemfile "Gemfile.d/i18n_tools_and_rake_tasks.rb"
eval_gemfile "Gemfile.d/icu.rb"
eval_gemfile "Gemfile.d/jobs_server.rb"
eval_gemfile "Gemfile.d/postgres.rb"
eval_gemfile "Gemfile.d/redis.rb"
eval_gemfile "Gemfile.d/rubocop.rb"
eval_gemfile "Gemfile.d/test.rb"
