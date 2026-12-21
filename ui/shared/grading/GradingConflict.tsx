import {useScope as createI18nScope} from '@canvas/i18n'
import {Button} from '@instructure/ui-buttons'
import {Heading} from '@instructure/ui-heading'
import {Modal} from '@instructure/ui-modal'
import React from 'react'
import {createRoot} from 'react-dom/client'

const I18n = createI18nScope('grading')

export function isGradingConflict(status: number, data: unknown) {
  return (
    status === 409 &&
    typeof data === 'object' &&
    data !== null &&
    'error' in data &&
    data.error === 'stale_grading_revision'
  )
}

// Keep the original editor and a copyable snapshot in this tab. Never put judge comments or
// scores in persistent browser storage, the URL, or a request replayed against a new revision.
export function showGradingConflict(draft: string, url = window.location.href) {
  const mount = document.body.appendChild(document.createElement('div'))
  const root = createRoot(mount)
  const dismiss = () => {
    root.unmount()
    mount.remove()
  }
  const title = I18n.t('Grade or rubric changed')
  root.render(
    <Modal open={true} label={title} onDismiss={dismiss} size="small">
      <Modal.Header>
        <Heading>{title}</Heading>
      </Modal.Header>
      <Modal.Body>
        <p>
          {I18n.t(
            'Another judge saved changes. Your draft was not saved. Reload in a new tab to compare the latest grade and rubric while keeping this draft here.',
          )}
        </p>
        <textarea
          aria-label={I18n.t('Unsaved draft')}
          readOnly={true}
          rows={5}
          style={{width: '100%'}}
          value={draft || I18n.t('Clear grade')}
        />
      </Modal.Body>
      <Modal.Footer>
        <Button onClick={dismiss} margin="0 small 0 0">
          {I18n.t('Dismiss')}
        </Button>
        <Button color="primary" href={url} target="_blank" rel="noopener noreferrer">
          {I18n.t('Reload in a new tab')}
        </Button>
      </Modal.Footer>
    </Modal>,
  )
}
