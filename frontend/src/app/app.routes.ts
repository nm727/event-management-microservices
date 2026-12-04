import { Routes } from '@angular/router';
import { EventsListComponent } from './features/events-list.component';
import { EventDetailComponent } from './features/event-detail.component';
import { ResourcesComponent } from './features/resources.component';
export const routes:Routes=[
 {path:'events',component:EventsListComponent,title:'Events | Event workspace'},
 {path:'events/:id',component:EventDetailComponent,title:'Event details | Event workspace'},
 {path:'participants',component:ResourcesComponent,data:{kind:'participants'},title:'Participants | Event workspace'},
 {path:'logistics',component:ResourcesComponent,data:{kind:'logistics'},title:'Logistics | Event workspace'},
 {path:'',pathMatch:'full',redirectTo:'events'},
 {path:'**',redirectTo:'events'}
];