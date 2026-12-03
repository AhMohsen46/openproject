# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.
#
# See COPYRIGHT and LICENSE files for more details.
#++

require "spec_helper"

RSpec.describe Import::JiraCreateStatusesJob, "for a status that two imports create at the same time" do
  include_context "with real database commits"
  include_context "with a jira demo issue"

  let(:other_jira_import) { create(:jira_import, jira:, author:) }
  let(:other_jira_project) do
    create(:jira_project, jira_import: other_jira_import, origin_id: jira_project_id, payload: jira_project_payload)
  end
  let!(:other_jira_issue) do
    create(:jira_issue, jira_import: other_jira_import, jira_project: other_jira_project, origin_id: "10405",
                        payload: jira_issue_payload)
  end
  let!(:other_jira_status) do
    create(:jira_status, jira_import: other_jira_import, origin_id: "3", payload: { "id" => "3", "name" => "In Progress" })
  end

  # Keeps the first import's status uncommitted until the second import's job has finished or waits on it.
  def create_statuses_of_both_imports
    second_job = nil
    ActiveRecord::Base.transaction do
      described_class.perform_now(jira_import.id)
      second_job = Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          described_class.perform_now(other_jira_import.id)
        end
      end
      Timeout.timeout(10) { sleep 0.05 while second_job.alive? && !another_session_waits_on_this_one? }
    end
  ensure
    second_job&.join
  end

  it "creates the status once and lets the second import reuse it" do
    create_statuses_of_both_imports

    expect(Status.where(name: "In Progress").count).to eq(1)
    expect(Import::JiraOpenProjectReference.where(jira_import: other_jira_import, op_entity_class: "Status")
             .pluck(:uses_existing)).to eq([true])
  end
end
