import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { API_BASE_URL } from './api-base-url';
import { Logistics, LogisticsInput } from './models';
@Injectable({providedIn:'root'})
export class LogisticsApiService {
  private http=inject(HttpClient);
  private base=inject(API_BASE_URL).replace(/\/$/,'')+'/logistics';
  getAll(){return this.http.get<Logistics[]>(this.base)}
  create(value:LogisticsInput){return this.http.post<Logistics>(this.base,value)}
  update(id:number,value:LogisticsInput){return this.http.put<Logistics>(this.base+'/'+id,value)}
  delete(id:number){return this.http.delete<void>(this.base+'/'+id)}
}
