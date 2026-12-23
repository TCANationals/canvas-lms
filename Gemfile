# frozen_string_literal: true

source "https://rubygems.org/"

require_relative "config/canvas_rails_switcher"

gem "bundler", "~> 2.2"
gem "simply_versioned", path: "gems/plugins/simply_versioned"

Dir.glob("Gemfile.d/*.rb", base: __dir__).each { |file| eval_gemfile(file) }
