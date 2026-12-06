# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "rake", "~> 13.0"
# 5.26.0 supports Ruby 3.0 but excludes Ruby 4; 5.26.1+ requires Ruby 3.1.
gem "minitest", RUBY_VERSION.start_with?("3.0.") ? "= 5.26.0" : "~> 5.27.0"
gem "webmock", "~> 3.0"
gem "public_suffix", "~> 6.0" # 7.x requires Ruby 3.2; keep the lock usable on 3.0.
gem "irb", ">= 1.3", "< 2" # bin/console; IRB is a bundled gem on current Ruby.
