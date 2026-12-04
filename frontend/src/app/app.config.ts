import { timeout } from 'rxjs';
import {
  ApplicationConfig,
  EnvironmentProviders,
  Provider,
  provideBrowserGlobalErrorListeners,
} from '@angular/core';
import { provideHttpClient, withInterceptors } from '@angular/common/http';
import { provideRouter } from '@angular/router';
import { API_BASE_URL } from './core/api-base-url';
import { routes } from './app.routes';

export function appConfig(apiBaseUrl = '/api'): ApplicationConfig {
  const providers: (Provider | EnvironmentProviders)[] = [
    provideBrowserGlobalErrorListeners(),
    provideHttpClient(withInterceptors([(req,next)=>next(req).pipe(timeout(15000))])),
    provideRouter(routes),
    { provide: API_BASE_URL, useValue: apiBaseUrl },
  ];
  return { providers };
}
