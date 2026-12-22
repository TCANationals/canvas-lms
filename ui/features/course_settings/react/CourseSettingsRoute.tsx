/*
 * Copyright (C) 2025 - present Instructure, Inc.
 *
 * This file is part of Canvas.
 *
 * Canvas is free software: you can redistribute it and/or modify it under
 * the terms of the GNU Affero General Public License as published by the Free
 * Software Foundation, version 3 of the License.
 *
 * Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
 * WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
 * A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
 * details.
 *
 * You should have received a copy of the GNU Affero General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

import React from 'react'
import {Portal} from '@instructure/ui-portal'
import FeatureFlags from '@canvas/feature-flags'
import {AmsLoader} from '../../../shared/ams'

type PortalMount = {
  mountPoint: HTMLElement
  component: JSX.Element
}

// This is set up so it can be used to render multiple portals across the
// entire settings page settings page React code! Just repeat the pattern
// for each tab or bundle you want to render.

// Feature Flags tab
function featureFlagsTab(portals: PortalMount[]): void {
  const mountPoint = document.getElementById('tab-features-mount')
  if (!mountPoint) return
  portals.push({
    mountPoint,
    component: <FeatureFlags disableDefaults={undefined} hiddenFlags={undefined} />,
  })
}

// Quiz Settings tab
function quizSettingsTab(portals: PortalMount[]): void {
  const mountPoint = document.getElementById('tab-quiz-settings-mount')
  if (!mountPoint) return

  if (ENV.FEATURES.ams_root_account_integration) {
    portals.push({
      mountPoint,
      component: (
        <>
          <div id="ams_container"></div>
          <AmsLoader containerId="ams_container" />
        </>
      ),
    })
  }
}

export function Component(): JSX.Element | null {
  const portals: Array<PortalMount> = []

  featureFlagsTab(portals)
  quizSettingsTab(portals)

  return (
    <>
      {portals.map(({mountPoint, component}) => (
        <Portal key={mountPoint.id} open={true} mountNode={mountPoint}>
          {component}
        </Portal>
      ))}
    </>
  )
}
