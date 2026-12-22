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

describe MasterCourses::MasterContentTag do
  before :once do
    course_factory
    @template = MasterCourses::MasterTemplate.set_as_master_course(@course)
  end

  describe "#migration_id" do
    it "matches the generated migration_ids from CCHelper" do
      page = @course.wiki_pages.create!(title: "blah")

      expect(@template.create_content_tag_for!(page).migration_id).to eq @template.migration_id_for(page)
    end
  end

  describe "#touch_content_if_restrictions_tightened" do
    before :once do
      course_factory
      @template = MasterCourses::MasterTemplate.set_as_master_course(@course)
      @assignment = @course.assignments.create!
      @time = 42.seconds.ago
      Assignment.where(id: @assignment).update_all(updated_at: @time)
    end

    it "does not touch when the tag is created" do
      @template.create_content_tag_for!(@assignment, restrictions: { content: true })
      expect(@assignment.reload.updated_at.to_i).to eq @time.to_i
    end

    it "touches when the tag has any restriction tighted" do
      tag = @template.create_content_tag_for!(@assignment, restrictions: { content: true })
      tag.update_attribute(:restrictions, { lock_settings: true })
      expect(@assignment.reload.updated_at.to_i).not_to eq @time.to_i
    end

    it "does not touch when the tag has restrictions loosened" do
      tag = @template.create_content_tag_for!(@assignment, restrictions: { content: true, settings: true })
      tag.update_attribute(:restrictions, { lock_settings: false })
      expect(@assignment.reload.updated_at.to_i).to eq @time.to_i
    end
  end

  describe "fetch_module_item_restrictions_for_child" do
    it "fetches restrictions for module items in a most fancy fashion" do
      @copy_from = course_factory
      @template = MasterCourses::MasterTemplate.set_as_master_course(@copy_from)
      page = @copy_from.wiki_pages.create!(title: "Page")
      page_master_tag = @template.create_content_tag_for!(page)
      expect(page_master_tag.root_account).to eq @copy_from.root_account
      assmt = @copy_from.assignments.create!
      restrictions = { all: true }
      assmt_master_tag = @template.create_content_tag_for!(assmt, { restrictions: })

      @copy_to = course_factory
      sub = @template.add_child_course!(@copy_to)
      copied_page = @copy_to.wiki_pages.create!(title: "Page", migration_id: page_master_tag.migration_id)
      copied_assmt = @copy_to.assignments.create!(migration_id: assmt_master_tag.migration_id)
      [copied_page, copied_assmt].each { |obj| sub.create_content_tag_for!(obj) }

      mod = @copy_to.context_modules.create!(name: "something")
      tag1 = mod.add_item(id: copied_page.id, type: "wiki_page")
      tag2 = mod.add_item(id: copied_assmt.id, type: "assignment")

      item_restriction_map = MasterCourses::MasterContentTag.fetch_module_item_restrictions_for_child([tag1.id, tag2.id])
      expect(item_restriction_map).to eq({ tag1.id => {}, tag2.id => restrictions })
    end
  end

  describe "fetch_module_item_restrictions_for_master" do
    it "fetches restrictions for module items on the master-side" do
      @copy_from = course_factory
      @template = MasterCourses::MasterTemplate.set_as_master_course(@copy_from)
      page = @copy_from.wiki_pages.create!(title: "Page")
      @template.create_content_tag_for!(page)
      assmt = @copy_from.assignments.create!
      restrictions = { content: true }
      @template.create_content_tag_for!(assmt, { restrictions: })

      mod = @copy_from.context_modules.create!(name: "something")
      tag1 = mod.add_item(id: page.id, type: "wiki_page")
      tag2 = mod.add_item(id: assmt.id, type: "assignment")
      item_restriction_map = MasterCourses::MasterContentTag.fetch_module_item_restrictions_for_master([tag1.id, tag2.id])
      expect(item_restriction_map).to eq({ tag1.id => {}, tag2.id => restrictions })
    end
  end

  describe "#quiz_lti_content?" do
    context "when the content_type is not 'Assignment'" do
      it "returns false" do
        course_module = @course.context_modules.create!(name: "something")
        restrictions = { content: true }
        tag = @template.create_content_tag_for!(course_module, { restrictions: })

        expect(tag.quiz_lti_content?).to be(false)
      end
    end

    context "when the content_type is 'Assignment'" do
      it "returns false if the assignment is not a New Quiz" do
        assignment = @course.assignments.create!
        restrictions = { content: true }
        tag = @template.create_content_tag_for!(assignment, { restrictions: })

        expect(tag.quiz_lti_content?).to be(false)
      end

      it "returns true if the assignment is a New Quiz" do
        assignment = @course.assignments.create!
        restrictions = { content: true }
        allow_any_instance_of(Assignment).to receive(:quiz_lti?).and_return(true)
        tag = @template.create_content_tag_for!(assignment, { restrictions: })

        expect(tag.quiz_lti_content?).to be(true)
      end
    end
  end
end
