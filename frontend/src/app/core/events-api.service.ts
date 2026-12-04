import { inject, Injectable } from '@angular/core';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { catchError, exhaustMap, filter, map, Observable, of, switchMap, take, throwError, timeout, timer } from 'rxjs';
import { API_BASE_URL } from './api-base-url';
import { EventInput, EventRecord, EventView, ManagedEvent, EventLinks, EventSummary, HistoryItem } from './models';

@Injectable({providedIn:'root'})
export class EventsApiService {
  private http = inject(HttpClient);
  private base = inject(API_BASE_URL).replace(/\/$/, '') + '/events';
  getAll(): Observable<ManagedEvent[]> {
    // Read legacy rows first, then classify against the current projection mapping.
    // If classification fails, fail closed instead of exposing unsafe edit buttons.
    return this.http.get<EventRecord[]>(this.base).pipe(switchMap(rows =>
      this.projections().pipe(map(views => rows.map(row => ({...row, ...views.find(v => v.idEvent === row.idEvent)}))))));
  }
  projections() { return this.http.get<EventView[]>(this.base + '/cqrs/queries'); }
  get(id: number): Observable<ManagedEvent> {
    return this.http.get<EventRecord>(this.base+'/'+id).pipe(switchMap(row =>
      this.projections().pipe(map(views => ({...row, ...views.find(v=>v.idEvent===id)})))));
  }
  projection(id: string) { return this.http.get<EventView>(this.base+'/cqrs/queries/'+id); }
  create(input: EventInput, aggregateId?: string): Observable<ManagedEvent> {
    return aggregateId
      ? this.http.post(this.base+'/cqrs/commands', {...input, aggregateId}).pipe(switchMap(()=>this.waitFor(aggregateId, v=>!!v)))
      : this.http.post<EventRecord>(this.base,input);
  }
  update(id: number, input: EventInput): Observable<ManagedEvent> {
    // Resolve again immediately before writing: never rely on a stale list or caller flag.
    return this.get(id).pipe(switchMap(event => event.aggregateId
      ? this.http.put(this.base+'/cqrs/commands/'+event.aggregateId,input).pipe(switchMap(()=>
          this.waitFor(event.aggregateId!,v=>!!v && v.description===input.description && v.dateDebut===input.dateDebut && v.dateFin===input.dateFin)))
      : this.http.put<EventRecord>(this.base+'/'+id,input)));
  }
  delete(id:number): Observable<unknown> {
    return this.get(id).pipe(switchMap(event => event.aggregateId
      ? this.http.delete(this.base+'/cqrs/commands/'+event.aggregateId).pipe(switchMap(()=>
          this.poll(event.aggregateId!,v=>v===null)))
      : this.http.delete(this.base+'/'+id)));
  }
  waitFor(id:string, ready:(v:EventView|null)=>boolean = v=>!!v):Observable<EventView> {
    return this.poll(id,ready).pipe(map(v=>v!));
  }
  private poll(id:string,ready:(v:EventView|null)=>boolean):Observable<EventView|null> {
    return timer(0,750).pipe(exhaustMap(()=>this.projection(id).pipe(
      catchError((e:HttpErrorResponse)=>e.status===404 ? of(null) : throwError(()=>e)))),
      filter(ready),take(1),timeout(30000));
  }
  links(id:number) { return this.http.get<EventLinks>(this.base+'/'+id+'/assignments'); }
  summary(id:number) { return this.http.get<EventSummary>(this.base+'/'+id+'/summary'); }
  assign(id:number,kind:'participants'|'logistics',remoteId:number) {
    return this.http.post<EventLinks>(this.base+'/'+id+'/'+kind+'/'+remoteId,null);
  }
  history(id:string) { return this.http.get<HistoryItem[]>(this.base+'/cqrs/queries/'+id+'/history'); }
}
