import { signal } from '@angular/core';
import { apiErrorMessage } from './api-error';
export class UiState {
  readonly busy=signal(false);
  readonly error=signal('');
  readonly notice=signal('');
  async action(work:()=>Promise<void>,message='Saved successfully.'):Promise<void>{
    if(this.busy()) return;
    this.busy.set(true);this.error.set('');this.notice.set('');
    try {await work();this.notice.set(message)} catch(e){this.error.set(apiErrorMessage(e))}
    finally{this.busy.set(false)}
  }
}
