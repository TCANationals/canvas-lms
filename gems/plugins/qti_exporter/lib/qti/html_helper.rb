# frozen_string_literal: true

#
# Copyright (C) 2016 - present Instructure, Inc.
#
# This file is part of Canvas.
#
# Canvas is free software: you can redistribute it and/or modify it under
# the terms of the GNU Affero General Public License as published by the Free
# Software Foundation, version 3 of the License.
#
# Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
# WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
# A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
# details.
#
# You should have received a copy of the GNU Affero General Public License along
# with this program. If not, see <http://www.gnu.org/licenses/>.

require "nokogiri"
require "sanitize"

module Qti
  module HtmlHelper
    def sanitize_html_string(string, remove_extraneous_nodes: false)
      sanitize_html!(Nokogiri::HTML5.fragment(string), remove_extraneous_nodes:)
    end

    def sanitize_html!(node, remove_extraneous_nodes: false)
      # root may not be an html element, so we just sanitize its children so we
      # don't blow away the whole thing
      node.children.each do |child|
        Sanitize.clean_node!(child, CanvasSanitize::SANITIZE)
      end

      if remove_extraneous_nodes
        while true
          node.children.each do |child|
            break unless (child.text? && child.text =~ /\A\s+\z/) || (child.element? && child.name.casecmp?("br"))

            child.remove
          end

          node.children.reverse_each do |child|
            break unless (child.text? && child.text =~ /\A\s+\z/) || (child.element? && child.name.casecmp?("br"))

            child.remove
          end
          break unless node.children.size == 1 && %w[p div span].include?(node.child.name)
          break if !node.child.attributes.empty? && !has_known_meta_class(node.child)

          node = node.child
        end
      end
      yield node if block_given?

      node.inner_html.strip
    end

    def clear_html(text)
      text.gsub(%r{</?[^>\n]*>}, "").gsub(/&#\d+;/) do |m|
        m[2..].to_i.chr(text.encoding)
      rescue RangeError
        ""
      end.gsub(/&\w+;/, "").gsub(/(?:\\r\\n)+/, "\n")
    end

    # returns a tuple of [text, html]
    # html is null if it's not an html blob
    def detect_html(node)
      if (text_node = node.at_css("div.text"))
        return [text_node.text.strip, nil]
      end

      text = clear_html(node.text.gsub(/\s+/, " ")).strip
      html_node = node.at_css("div.html") || (node.name.casecmp?("div") && node["class"] =~ /\bhtml\b/)
      is_html = html_node && @flavor == Qti::Flavors::CANVAS
      # heuristic for detecting html: the sanitized html node is more than just a container for a single text node
      sanitized = sanitize_html!(html_node ? Nokogiri::HTML5.fragment(node.text) : node, remove_extraneous_nodes: true) { |s| is_html ||= !(s.children.size == 1 && s.children.first.is_a?(Nokogiri::XML::Text)) }
      if sanitized.present?
        if is_html
          html = sanitized
        else
          text = sanitized.gsub(/\s+/, " ").strip
        end
      end
      [text, html]
    end
  end
end
