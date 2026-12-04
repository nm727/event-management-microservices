import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { API_BASE_URL } from './api-base-url';
import { Participant, ParticipantInput } from './models';
@Injectable({providedIn:'root'})
export class ParticipantApiService {
  private http=inject(HttpClient);
  private base=inject(API_BASE_URL).replace(/\/$/,'')+'/participants';
  getAll(){return this.http.get<Participant[]>(this.base)}
  create(value:ParticipantInput){return this.http.post<Participant>(this.base,value)}
  update(id:number,value:ParticipantInput){return this.http.put<Participant>(this.base+'/'+id,value)}
  delete(id:number){return this.http.delete<void>(this.base+'/'+id)}
}
