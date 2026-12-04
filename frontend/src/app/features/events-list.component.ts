import { HttpErrorResponse } from '@angular/common/http';
import { Component, OnInit, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { DecimalPipe } from '@angular/common';
import { RouterLink } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { EventsApiService } from '../core/events-api.service';
import { EventInput, ManagedEvent } from '../core/models';
import { UiState } from '../core/ui-state';
@Component({
 selector:'app-events-list',standalone:true,imports:[FormsModule,DecimalPipe,RouterLink],
 templateUrl:'./events-list.html'
})
export class EventsListComponent extends UiState implements OnInit {
 readonly api=inject(EventsApiService);
 readonly events=signal<ManagedEvent[]>([]);
 readonly search=signal('');
 readonly filtered=computed(()=>this.events().filter(e=>e.description.toLowerCase().includes(this.search().toLowerCase())));
 readonly editing=signal<ManagedEvent|null>(null);
 readonly showForm=signal(false);
 readonly pendingId=signal('');
 mode:'cqrs'|'legacy'='cqrs';
 form:EventInput={description:'',dateDebut:'',dateFin:''};
 ngOnInit(){void this.load()}
 load(){return this.action(async()=>{this.events.set(await firstValueFrom(this.api.getAll()))},'')}
 open(event?:ManagedEvent){this.editing.set(event??null);this.form=event?{description:event.description,dateDebut:event.dateDebut,dateFin:event.dateFin}:{description:'',dateDebut:'',dateFin:''};this.mode=event&&!event.aggregateId?'legacy':'cqrs';this.showForm.set(true);this.error.set('');}
 valid(){return !!this.form.description.trim() && !!this.form.dateDebut && !!this.form.dateFin && this.form.dateFin>=this.form.dateDebut}
 save(){
   if(!this.valid()||this.pendingId())return;
   return this.action(async()=>{
     const event=this.editing();const input={...this.form,description:this.form.description.trim()};
     if(event) await firstValueFrom(this.api.update(event.idEvent,input));
     else {
       const id=this.mode==='cqrs'?crypto.randomUUID():undefined;
       if(id)this.pendingId.set(id);
       try { await firstValueFrom(this.api.create(input,id)); }
       catch (error) {
         if(error instanceof HttpErrorResponse && error.status===400)this.pendingId.set('');
         throw error;
       }
       this.pendingId.set('');
     }
     this.showForm.set(false);this.events.set(await firstValueFrom(this.api.getAll()));
   },'Event saved. Projection confirmed.');
 }
 checkPending(){return this.action(async()=>{
   await firstValueFrom(this.api.waitFor(this.pendingId()));
   this.pendingId.set('');this.showForm.set(false);this.events.set(await firstValueFrom(this.api.getAll()));
 },'Event creation confirmed.')}
 remove(event:ManagedEvent){
   if(!confirm('Delete "'+event.description+'"? Remote participants and logistics will be preserved.'))return;
   return this.action(async()=>{await firstValueFrom(this.api.delete(event.idEvent));this.events.set(await firstValueFrom(this.api.getAll()))},'Event deleted.');
 }
}
