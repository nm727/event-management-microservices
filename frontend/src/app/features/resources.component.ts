import { Component, inject, OnInit, signal } from '@angular/core';
import { ActivatedRoute } from '@angular/router';
import { FormsModule } from '@angular/forms';
import { DecimalPipe } from '@angular/common';
import { firstValueFrom } from 'rxjs';
import { ParticipantApiService } from '../core/participant-api.service';
import { LogisticsApiService } from '../core/logistics-api.service';
import { Participant, Logistics, ParticipantInput, LogisticsInput, Tache } from '../core/models';
import { UiState } from '../core/ui-state';
@Component({selector:'app-resources',standalone:true,imports:[FormsModule,DecimalPipe],templateUrl:'./resources.html'})
export class ResourcesComponent extends UiState implements OnInit {
 readonly isParticipant=inject(ActivatedRoute).snapshot.data['kind']==='participants';
 readonly title=this.isParticipant?'Participants':'Logistics';
 readonly participants=signal<Participant[]>([]);
 readonly logistics=signal<Logistics[]>([]);
 readonly showForm=signal(false);
 readonly roles:Tache[]=['ORGANISATEUR','ANIMATEUR','SERVEUR','INVITE'];
 private people=inject(ParticipantApiService);
 private items=inject(LogisticsApiService);
 editingId:number|null=null;
 person:ParticipantInput={nom:'',prenom:'',tache:'ORGANISATEUR'};
 item:LogisticsInput={description:'',reserve:true,prixUnit:0,quantite:1};
 ngOnInit(){void this.load()}
 private async read(){if(this.isParticipant)this.participants.set(await firstValueFrom(this.people.getAll()));else this.logistics.set(await firstValueFrom(this.items.getAll()));}
 load(){return this.action(()=>this.read(),'')}
 open(person?:Participant,item?:Logistics){
   this.editingId=person?.idPart??item?.idLog??null;
   this.person=person?{nom:person.nom,prenom:person.prenom,tache:person.tache}:{nom:'',prenom:'',tache:'ORGANISATEUR'};
   this.item=item?{description:item.description,reserve:item.reserve,prixUnit:item.prixUnit,quantite:item.quantite}:{description:'',reserve:true,prixUnit:0,quantite:1};
   this.error.set('');this.showForm.set(true);
 }
 valid(){return this.isParticipant?!!this.person.nom.trim()&&!!this.person.prenom.trim():
   !!this.item.description.trim()&&this.item.prixUnit>=0&&Number.isInteger(this.item.quantite)&&this.item.quantite>=0;}
 save(){
   if(!this.valid())return;
   return this.action(async()=>{
     if(this.isParticipant){
       const data={...this.person,nom:this.person.nom.trim(),prenom:this.person.prenom.trim()};
       await firstValueFrom(this.editingId?this.people.update(this.editingId,data):this.people.create(data));
     }else{
       const data={...this.item,description:this.item.description.trim()};
       await firstValueFrom(this.editingId?this.items.update(this.editingId,data):this.items.create(data));
     }
     this.showForm.set(false);await this.read();
   });
 }
 remove(id:number,label:string){
   if(!confirm('Delete "'+label+'"? Events referencing it will report a missing resource.'))return;
   return this.action(async()=>{if(this.isParticipant)await firstValueFrom(this.people.delete(id));else await firstValueFrom(this.items.delete(id));await this.read();},'Resource deleted.');
 }
}
