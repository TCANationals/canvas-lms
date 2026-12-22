// Copyright (C) 2024 - present Instructure, Inc.
//
// This file is part of Canvas.
//
// Canvas is free software: you can redistribute it and/or modify it under
// the terms of the GNU Affero General Public License as published by the Free
// Software Foundation, version 3 of the License.
//
// Canvas is distributed in the hope that it will be useful, but WITHOUT ANY
// WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR
// A PARTICULAR PURPOSE. See the GNU Affero General Public License for more
// details.
//
// You should have received a copy of the GNU Affero General Public License along
// with this program. If not, see <http://www.gnu.org/licenses/>.

import fakeENV from '@canvas/test-utils/fakeENV'
import {MockedQueryClientProvider} from '@canvas/test-utils/query'
import {QueryClient} from '@tanstack/react-query'
import {cleanup, render, screen, waitFor} from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import {type MockedFunction} from 'vitest'
import MobileGlobalMenu from '../MobileGlobalMenu'
import {useSwitchExperience} from '../mutations/useSwitchExperience'
vi.mock('../mutations/useSwitchExperience', () => ({
  useSwitchExperience: vi.fn(),
}))

const mockedUseSwitchExperience = useSwitchExperience as MockedFunction<typeof useSwitchExperience>

describe('MobileGlobalMenu', () => {
  beforeEach(() => {
    mockedUseSwitchExperience.mockReturnValue({mutate: vi.fn()} as any)
  })

  afterEach(() => {
    cleanup()
  })

  const setup = (
    hasCareer: boolean = false,
  ) => {
    const queryClient = new QueryClient()

    queryClient.setQueryData(['experience_summary'], {
      available_apps: hasCareer ? ['career_learner'] : [],
    })
    return render(
      <MockedQueryClientProvider client={queryClient}>
        <MobileGlobalMenu onDismiss={() => {}} />
      </MockedQueryClientProvider>,
    )
  }

  it('renders Canvas Career link when career enrollment is available', async () => {
    setup(true)
    expect(await screen.findByText('Canvas Career')).toBeInTheDocument()
  })

  it('calls switchExperience mutate when Canvas Career link clicked', async () => {
    const mutateMock = vi.fn()
    mockedUseSwitchExperience.mockReturnValue({mutate: mutateMock} as any)
    setup(true)
    const link = await screen.findByText('Canvas Career')
    await userEvent.click(link)
    await waitFor(() => {
      expect(mutateMock).toHaveBeenCalled()
    })
  })
})
