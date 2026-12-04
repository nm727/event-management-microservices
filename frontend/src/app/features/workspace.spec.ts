import { TestBed } from '@angular/core/testing';
import { ActivatedRoute, provideRouter } from '@angular/router';
import { HttpErrorResponse } from '@angular/common/http';
import { of, throwError } from 'rxjs';
import { EventsListComponent } from './events-list.component';
import { EventDetailComponent } from './event-detail.component';
import { ResourcesComponent } from './resources.component';
import { EventsApiService } from '../core/events-api.service';
import { ParticipantApiService } from '../core/participant-api.service';
import { LogisticsApiService } from '../core/logistics-api.service';
const event={idEvent:7,description:'Conference',dateDebut:'2027-01-01',dateFin:'2027-01-02',cout:0,aggregateId:'uuid-7'};
describe('Event form',()=>{
 let api:any;
 beforeEach(()=>{api={getAll:vi.fn(()=>of([event])),create:vi.fn(),delete:vi.fn()};TestBed.configureTestingModule({imports:[EventsListComponent],providers:[provideRouter([]),{provide:EventsApiService,useValue:api}]});});
 it('rejects reversed dates without sending commands',async()=>{
  const c=TestBed.createComponent(EventsListComponent).componentInstance;c.form={description:'Test',dateDebut:'2027-02-02',dateFin:'2027-01-01'};await c.save();expect(api.create).not.toHaveBeenCalled();
 });
 it('asks for confirmation and honours cancellation',async()=>{
  const confirm=vi.spyOn(window,'confirm').mockReturnValue(false);
  const c=TestBed.createComponent(EventsListComponent).componentInstance;await c.remove(event);expect(api.delete).not.toHaveBeenCalled();confirm.mockRestore();
 });
 it('keeps a pending UUID after an ambiguous create failure',async()=>{
  api.create.mockReturnValue(throwError(()=>new HttpErrorResponse({status:503})));
  const c=TestBed.createComponent(EventsListComponent).componentInstance;c.form={...event};await c.save();
  expect(c.pendingId()).toMatch(/^[0-9a-f-]{36}$/);await c.save();expect(api.create).toHaveBeenCalledTimes(1);
 });
 it('allows correcting a rejected create command after HTTP 400',async()=>{
  api.create.mockReturnValue(throwError(()=>new HttpErrorResponse({status:400})));
  const c=TestBed.createComponent(EventsListComponent).componentInstance;c.form={...event};await c.save();
  expect(c.pendingId()).toBe('');expect(c.error()).toBeTruthy();await c.save();expect(api.create).toHaveBeenCalledTimes(2);
 });
 it('renders an actionable empty state',async()=>{
  api.getAll.mockReturnValue(of([]));const f=TestBed.createComponent(EventsListComponent);f.detectChanges();await f.whenStable();f.detectChanges();expect(f.nativeElement.textContent).toContain('No events to display');
 });
});
describe('Event details during a dependency outage',()=>{
 it('keeps stored IDs and never displays a fake zero live cost',async()=>{
  TestBed.configureTestingModule({imports:[EventDetailComponent],providers:[provideRouter([]),
   {provide:ActivatedRoute,useValue:{snapshot:{paramMap:new Map([['id','7']])}}},
   {provide:EventsApiService,useValue:{get:()=>of(event),links:()=>of({participantIds:[3],logisticsIds:[9]}),summary:()=>throwError(()=>new HttpErrorResponse({status:503}))}},
   {provide:ParticipantApiService,useValue:{getAll:()=>of([])}},{provide:LogisticsApiService,useValue:{getAll:()=>of([])}}]});
  const f=TestBed.createComponent(EventDetailComponent);f.detectChanges();await f.whenStable();f.detectChanges();
  expect(f.componentInstance.links()?.logisticsIds).toEqual([9]);expect(f.componentInstance.summary()).toBeNull();
  expect(f.nativeElement.textContent).toContain('Unavailable');expect(f.nativeElement.querySelector('[data-testid="reserved-cost"]')).toBeNull();
 });
});
describe('Logistics validation',()=>{
 it('rejects negative prices and fractional quantities',()=>{
  TestBed.configureTestingModule({imports:[ResourcesComponent],providers:[
   {provide:ActivatedRoute,useValue:{snapshot:{data:{kind:'logistics'}}}},
   {provide:ParticipantApiService,useValue:{}},{provide:LogisticsApiService,useValue:{}}]});
  const c=TestBed.createComponent(ResourcesComponent).componentInstance;
  c.item={description:'Projector',reserve:true,prixUnit:-1,quantite:2};expect(c.valid()).toBe(false);
  c.item.prixUnit=120.5;c.item.quantite=1.5;expect(c.valid()).toBe(false);
 });
});