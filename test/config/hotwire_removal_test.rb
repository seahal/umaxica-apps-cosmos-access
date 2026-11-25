# frozen_string_literal: true

require "test_helper"

class HotwireRemovalTest < ActiveSupport::TestCase
  FORBIDDEN = /turbo|stimulus|@hotwired|importmap|data[-_]controller/i

  test "Access sources do not reference Hotwire" do
    paths = ["Gemfile", *Dir.glob("{config,app/views}/**/*", base: Rails.root)]
    violations =
      paths.flat_map do |path|
        source = Rails.root.join(path)
        next [] unless source.file?

        source.each_line.with_index(1).filter_map do |line, number|
          next unless line.match?(FORBIDDEN) || path.match?(FORBIDDEN)

          "#{path}:#{number}"
        end
      end

    assert_empty violations, "Hotwire references remain at #{violations.join(", ")}"
  end
end
