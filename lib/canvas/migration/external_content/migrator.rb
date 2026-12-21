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

module Canvas::Migration::ExternalContent
  class Migrator
    class << self
      def registered_services
        @registered_services ||= {}
      end

      def register_service(key, service)
        raise "service with the key #{key} is already registered" if registered_services[key] && registered_services[key] != service

        Canvas::Migration::ExternalContent::ServiceInterface.validate_service!(service)
        registered_services[key] = service
      end

      # tells the services to begin exporting
      # should return the info we need to go retrieve the exported data later (e.g. a status url)
      def begin_exports(course, content_export = nil, opts = {})
        pending_exports = {}
        registered_services.each do |key, service|
          next unless service.applies_to_course?(course)

          next if key == "quizzes_next_export" && should_load_new_quizzes_export?(content_export)

          begin
            if (export = service.begin_export(course, opts))
              pending_exports[key] = export
            end
          rescue => e
            Canvas::Errors.capture_exception(:external_content_migration, e)
          end
        end
        pending_exports
      end

      def retry_delay
        Setting.get("external_content_retry_delay_seconds", "20").to_i.seconds
      end

      def retry_limit
        Setting.get("external_content_retry_limit", "5").to_i
      end

      def retry_block_for_each(pending_keys)
        retry_count = 0

        while pending_keys.any? && retry_count <= retry_limit
          sleep(retry_delay) if retry_count > 0

          pending_keys.each do |service_key|
            pending_keys.delete(service_key) if yield(service_key)
          rescue => e
            pending_keys.delete(service_key) # don't retry if failed
            Canvas::Errors.capture_exception(:external_content_migration, e)
          end
          retry_count += 1
        end
        if pending_keys.any?
          message = "External content migrations timed out for #{pending_keys.join(", ")}"
          Canvas::Errors.capture_exception(:external_content_migration, message, :warn)
        end
      end

      # retrieves data from each service to be saved as JSON in the exported package
      def retrieve_exported_content(content_export, pending_exports)
        exported_content = {}

        retry_block_for_each(pending_exports.keys) do |key|
          pending_export = pending_exports[key]

          service = registered_services.fetch(key)
          if service.export_completed?(pending_export)
            service_data = service.retrieve_export(pending_export)
            exported_content[key] = Canvas::Migration::ExternalContent::Translator.new(content_export:).translate_data(service_data, :export) if service_data
            true
          end
        end

        exported_content
      end

      # sends back the imported content to the external services
      def send_imported_content(migration, imported_content)
        imported_content = Canvas::Migration::ExternalContent::Translator.new(content_migration: migration).translate_data(imported_content, :import)

        pending_imports = {}
        imported_content.each do |key, content|
          service = registered_services[key]
          next unless service

          begin
            if (import = service.send_imported_content(migration.context, migration, content))
              pending_imports[key] = import
            end
          rescue => e
            Canvas::Errors.capture_exception(:external_content_migration, e)
          end
        end
        ensure_imports_completed(pending_imports)
      end

      def ensure_imports_completed(pending_imports)
        # keep pinging until they're all finished
        retry_block_for_each(pending_imports.keys) do |key|
          registered_services.fetch(key).import_completed?(pending_imports[key])
        end
      end

      private

      def should_load_new_quizzes_export?(content_export)
        content_export&.contains_new_quizzes? && content_export.common_cartridge?
      end
    end
  end
end
