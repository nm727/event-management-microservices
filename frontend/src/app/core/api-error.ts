import { HttpErrorResponse } from '@angular/common/http';
export function apiErrorMessage(error: unknown, fallback = 'The request could not be completed.'): string {
  if (error instanceof HttpErrorResponse) {
    const messages: Record<number,string> = {
      0: 'Cannot reach the Gateway. Check the backend and your connection.',
      400: 'Check the form values and selected resource IDs.',
      404: 'This resource no longer exists. Refresh the page.',
      409: 'The operation conflicts with the current event state. Refresh before trying again.',
      429: 'Too many dependency lookups. Wait a second, then retry.',
      502: 'A dependent service returned invalid data. No reliable cost is available.',
      503: 'A required service is unavailable. Stored event data remains readable. Try again after recovery.'
    };
    return messages[error.status] ?? fallback;
  }
  if (error instanceof Error && error.name === 'TimeoutError') return 'Confirmation timed out. The command may have succeeded. Check its status before submitting again.';
  return fallback;
}
