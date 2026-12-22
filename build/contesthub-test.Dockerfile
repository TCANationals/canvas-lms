# Build the test environment separately; never derive production from it.
ARG RUBY_BASE=contesthub-ruby-base:local
FROM ${RUBY_BASE}
USER root
WORKDIR /usr/src/app
SHELL ["/bin/bash", "-eo", "pipefail", "-c"]
COPY --exclude=vendor/contesthub --chown=docker:docker . .
COPY --chown=docker:docker build/test/*.yml config/
USER docker
ENV RAILS_ENV=test TEST_CACHE_CLASSES=1 DISABLE_SPRING=1 BUNDLE_LOCKFILE=active BUNDLE_FROZEN=true
RUN --mount=type=bind,source=vendor/contesthub/ruby,target=/mirror \
    BUNDLE_JOBS=4 sh script/contesthub/ruby_install /mirror
CMD ["bash", "-ec", "bundle exec rake db:migrate && bundle exec rspec spec/integration/contesthub_contract_spec.rb spec/controllers/private_documents_controller_spec.rb spec/controllers/login/saml_controller_spec.rb spec/models/content_migration/archive_conflicts_spec.rb spec/lib/private_document_renderer_spec.rb spec/lib/score_statistics_generator_spec.rb spec/views/gradebooks/speed_grader.html.erb_spec.rb"]
