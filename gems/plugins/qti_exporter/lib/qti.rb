# frozen_string_literal: true

#
# Copyright (C) 2011 - present Instructure, Inc.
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
require "shellwords"

module Qti
  MANIFEST_FILE = "imsmanifest.xml"
  QTI_2_1_URL = "http://www.imsglobal.org/xsd/imsqti_v2p1"
  QTI_2_0_URL = "http://www.imsglobal.org/xsd/imsqti_v2p0"
  QTI_2_0_ITEM_URL = "http://www.imsglobal.org/xsd/imsqti_item_v2p0"
  QTI_2_1_ITEM_URL = "http://www.imsglobal.org/xsd/imsqti_item_v2p1"
  IMS_MD = "http://www.imsglobal.org/xsd/imsmd_v1p2"

  def self.migration_executable
    Rails.root.join("vendor/qti_migration_tool/migrate.py").to_s
  end

  def self.convert_questions(manifest_path, opts = {})
    questions = []
    doc = Nokogiri::XML(File.open(manifest_path))
    doc.css("manifest resources resource[type^=imsqti_item_xmlv2p]").each do |item|
      q = AssessmentItemConverter.create_instructure_question(opts.merge(manifest_node: item, base_dir: File.dirname(manifest_path)))
      questions << q if q
    end
    questions
  end

  def self.convert_assessments(manifest_path, opts = {})
    assessments = []
    doc = Nokogiri::XML(File.open(manifest_path))
    doc.css("manifest resources resource[type=imsqti_assessment_xmlv2p1], manifest resources resource[type=imsqti_test_xmlv2p1]").each do |item|
      a = AssessmentTestConverter.new(item, File.dirname(manifest_path)).create_instructure_quiz
      if Account.site_admin.feature_enabled?(:common_cartridge_qti_new_quizzes_import) && a && a[:migration_id] && opts && opts[:package_root]
        nq_assessment_path = opts[:package_root].item_path("non_cc_assessments/#{a[:migration_id]}.xml.qti")
        if File.exist?(nq_assessment_path)
          nq_assessment_file = Nokogiri::XML(File.open(nq_assessment_path))
          is_qti_new_quiz = nq_assessment_file.css("questestinterop assessment").first.attr("external_assignment_id").present?
          a[:qti_new_quiz] = true if is_qti_new_quiz
        end
      end
      assessments << a if a
    end
    assessments
  end

  def self.convert_xml(xml, opts = {})
    assessments = nil
    questions = nil
    Dir.mktmpdir do |dirname|
      xml_file = File.join(dirname, opts[:file_name] || "qti.xml")
      File.open(xml_file, "w") { |f| f << xml }

      # convert to 2.1
      dest_dir_2_1 = File.join(dirname, "qti_2_1")
      command = Qti.get_conversion_command(dest_dir_2_1, dirname)
      output = `#{command}`

      if $?.exitstatus == 0
        manifest = File.join(dest_dir_2_1, MANIFEST_FILE)
        questions = convert_questions(manifest, opts)
        assessments = convert_assessments(manifest, opts)
      else
        raise "Error running python qti converter: #{output}"
      end
    end
    [questions, assessments]
  end

  def self.get_conversion_command(out_dir, manifest_file, file_path_prepend = nil)
    args = ["python3", "-I", "-B", migration_executable]
    args << "--pathprepend=#{file_path_prepend}" if file_path_prepend
    args.push("--ucvars", "--nogui", "--overwrite", "--cpout=#{out_dir}", manifest_file.to_s)
    "#{Shellwords.join(args)} 2>&1"
  end
end
