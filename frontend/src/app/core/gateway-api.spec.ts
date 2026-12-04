import { TestBed } from '@angular/core/testing';
import { provideHttpClient, HttpErrorResponse } from '@angular/common/http';
import { provideHttpClientTesting, HttpTestingController } from '@angular/common/http/testing';
import { firstValueFrom } from 'rxjs';
import { EventsApiService } from './events-api.service';
import { ParticipantApiService } from './participant-api.service';
import { LogisticsApiService } from './logistics-api.service';
import { apiErrorMessage } from './api-error';
const input={description:'Conference',dateDebut:'2027-01-01',dateFin:'2027-01-02'};
const legacy={...input,idEvent:7,cout:0};
const view={...legacy,aggregateId:'uuid-7',version:0};
describe('Gateway APIs',()=>{
 let http:HttpTestingController;let events:EventsApiService;
 beforeEach(()=>{TestBed.configureTestingModule({providers:[provideHttpClient(),provideHttpClientTesting()]});http=TestBed.inject(HttpTestingController);events=TestBed.inject(EventsApiService);});
 afterEach(()=>{http.verify({ignoreCancelled:true});vi.useRealTimers()});
 it('classifies both Event workflows using Gateway paths',async()=>{
   const result=firstValueFrom(events.getAll());
   http.expectOne('/api/events').flush([legacy,{...legacy,idEvent:8}]);
   http.expectOne('/api/events/cqrs/queries').flush([view]);
   expect((await result).map(e=>e.aggregateId)).toEqual(['uuid-7',undefined]);
 });
 it('CQRS updates use commands and wait for the projection',async()=>{
   vi.useFakeTimers();const result=firstValueFrom(events.update(7,input));
   http.expectOne('/api/events/7').flush(legacy);
   http.expectOne('/api/events/cqrs/queries').flush([view]);
   const command=http.expectOne('/api/events/cqrs/commands/uuid-7');expect(command.request.method).toBe('PUT');command.flush({});
   await vi.advanceTimersByTimeAsync(0);
   http.expectOne('/api/events/cqrs/queries/uuid-7').flush(view);
   expect((await result).aggregateId).toBe('uuid-7');
   http.expectNone(r=>r.method==='PUT' && r.url==='/api/events/7');
 });
 it('legacy updates use the legacy endpoint only after classification',async()=>{
   const result=firstValueFrom(events.update(7,input));
   http.expectOne('/api/events/7').flush(legacy);http.expectOne('/api/events/cqrs/queries').flush([]);
   const write=http.expectOne('/api/events/7');expect(write.request.method).toBe('PUT');write.flush(legacy);
   expect((await result).idEvent).toBe(7);
 });
 it('fails closed if workflow classification is unavailable',async()=>{
   const result=firstValueFrom(events.delete(7)).catch(e=>e);
   http.expectOne('/api/events/7').flush(legacy);
   http.expectOne('/api/events/cqrs/queries').flush({}, {status:503,statusText:'Unavailable'});
   expect((await result as HttpErrorResponse).status).toBe(503);http.expectNone(r=>r.method==='DELETE');
 });
 it('CQRS creation retains caller UUID and polls through initial 404',async()=>{
   vi.useFakeTimers();const result=firstValueFrom(events.create(input,'uuid-7'));
   const post=http.expectOne('/api/events/cqrs/commands');expect(post.request.body.aggregateId).toBe('uuid-7');post.flush({});
   await vi.advanceTimersByTimeAsync(0);
   http.expectOne('/api/events/cqrs/queries/uuid-7').flush({}, {status:404,statusText:'Not yet projected'});
   await vi.advanceTimersByTimeAsync(750);http.expectOne('/api/events/cqrs/queries/uuid-7').flush(view);
   expect((await result).idEvent).toBe(7);
 });
 it('stops polling after the bounded deadline',async()=>{
   vi.useFakeTimers();const result=firstValueFrom(events.waitFor('uuid-7')).catch(e=>e);
   await vi.advanceTimersByTimeAsync(0);http.expectOne('/api/events/cqrs/queries/uuid-7');
   await vi.advanceTimersByTimeAsync(30001);expect((await result).name).toBe('TimeoutError');
 });
 it('CQRS deletion waits for query absence, never legacy DELETE',async()=>{
   vi.useFakeTimers();const result=firstValueFrom(events.delete(7));
   http.expectOne('/api/events/7').flush(legacy);http.expectOne('/api/events/cqrs/queries').flush([view]);
   const del=http.expectOne('/api/events/cqrs/commands/uuid-7');expect(del.request.method).toBe('DELETE');del.flush({});
   await vi.advanceTimersByTimeAsync(0);http.expectOne('/api/events/cqrs/queries/uuid-7').flush({}, {status:404,statusText:'Deleted'});
   expect(await result).toBeNull();http.expectNone(r=>r.method==='DELETE'&&r.url==='/api/events/7');
 });
 it('assigns IDs and uses authoritative remote reserved cost',async()=>{
   const assignment=firstValueFrom(events.assign(7,'logistics',9));
   const req=http.expectOne('/api/events/7/logistics/9');expect(req.request.method).toBe('POST');req.flush({logisticsIds:[9]});await assignment;
   const summary=firstValueFrom(events.summary(7));http.expectOne('/api/events/7/summary').flush({reservedCost:241});
   expect((await summary).reservedCost).toBe(241);
 });
 it('Participant writes match the microservice REST contract',async()=>{
   const data={nom:'Test',prenom:'A',tache:'INVITE' as const};
   const result=firstValueFrom(TestBed.inject(ParticipantApiService).update(2,data));
   const req=http.expectOne('/api/participants/2');expect(req.request.method).toBe('PUT');expect(req.request.body).toEqual(data);req.flush({idPart:2,...data});expect((await result).idPart).toBe(2);
 });
 it('Logistics writes address the resource ID',async()=>{
   const data={description:'Projector',reserve:true,prixUnit:120.5,quantite:2};
   const result=firstValueFrom(TestBed.inject(LogisticsApiService).update(9,data));
   const req=http.expectOne('/api/logistics/9');expect(req.request.method).toBe('PUT');req.flush({idLog:9,...data});expect((await result).quantite).toBe(2);
 });
});
describe('HTTP error guidance',()=>{
 for(const status of [400,404,409,429,502,503,0])it('explains HTTP '+status,()=>expect(apiErrorMessage(new HttpErrorResponse({status}))).not.toBe('The request could not be completed.'));
});
