import { Component, inject, OnInit, signal } from '@angular/core';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { FormsModule } from '@angular/forms';
import { DecimalPipe } from '@angular/common';
import { firstValueFrom } from 'rxjs';
import { EventsApiService } from '../core/events-api.service';
import { ParticipantApiService } from '../core/participant-api.service';
import { LogisticsApiService } from '../core/logistics-api.service';
import { ManagedEvent, EventLinks, EventSummary, Participant, Logistics, HistoryItem } from '../core/models';
import { UiState } from '../core/ui-state';
import { apiErrorMessage } from '../core/api-error';
@Component({selector:'app-event-detail',standalone:true,imports:[RouterLink,FormsModule,DecimalPipe],templateUrl:'./event-detail.html'})
export class EventDetailComponent extends UiState implements OnInit {
 readonly id=Number(inject(ActivatedRoute).snapshot.paramMap.get('id'));
 readonly api=inject(EventsApiService);
 readonly event=signal<ManagedEvent|null>(null);
 readonly links=signal<EventLinks|null>(null);
 readonly summary=signal<EventSummary|null>(null);
 readonly costError=signal('');
 readonly costLoading=signal(false);
 readonly catalogError=signal('');
 readonly people=signal<Participant[]>([]);
 readonly items=signal<Logistics[]>([]);
 readonly history=signal<HistoryItem[]|null>(null);
 readonly historyError=signal('');
 readonly historyLoading=signal(false);
 private participantApi=inject(ParticipantApiService);
 private logisticsApi=inject(LogisticsApiService);
 participantId:number|null=null;
 logisticsId:number|null=null;
 ngOnInit(){void this.load()}
 async load(){
   await this.action(async()=>{
     this.event.set(await firstValueFrom(this.api.get(this.id)));
     this.links.set(await firstValueFrom(this.api.links(this.id)));
   },'');
   if(this.event()){void this.refreshCost();void this.catalogs();}
 }
 async catalogs(){
   this.catalogError.set('');
   const results=await Promise.allSettled([firstValueFrom(this.participantApi.getAll()),firstValueFrom(this.logisticsApi.getAll())]);
   if(results[0].status==='fulfilled')this.people.set(results[0].value);else this.catalogError.set(apiErrorMessage(results[0].reason));
   if(results[1].status==='fulfilled')this.items.set(results[1].value);else this.catalogError.set(apiErrorMessage(results[1].reason));
 }
 async refreshCost(){
   if(this.costLoading())return;
   this.costLoading.set(true);this.costError.set('');this.summary.set(null);
   try{this.summary.set(await firstValueFrom(this.api.summary(this.id)))}
   catch(e){this.costError.set(apiErrorMessage(e))}
   finally{this.costLoading.set(false)}
 }
 assign(kind:'participants'|'logistics'){
   const id=kind==='participants'?this.participantId:this.logisticsId;if(!id)return;
   return this.action(async()=>{
     this.links.set(await firstValueFrom(this.api.assign(this.id,kind,id)));
     this.participantId=null;this.logisticsId=null;await this.refreshCost();
   },'Assignment saved.');
 }
 async showHistory(){
   const id=this.event()?.aggregateId;if(!id||this.historyLoading())return;
   this.historyLoading.set(true);this.historyError.set('');
   try{this.history.set(await firstValueFrom(this.api.history(id)))}
   catch(e){this.historyError.set(apiErrorMessage(e))}
   finally{this.historyLoading.set(false)}
 }
}
