export interface EventInput { description: string; dateDebut: string; dateFin: string }
export interface EventRecord extends EventInput { idEvent: number; cout: number }
export interface EventView extends EventRecord { aggregateId: string; version: number }
export interface ManagedEvent extends EventRecord { aggregateId?: string; version?: number }
export type Tache = 'ORGANISATEUR' | 'ANIMATEUR' | 'SERVEUR' | 'INVITE';
export interface Participant { idPart: number; nom: string; prenom: string; tache: Tache }
export type ParticipantInput = Omit<Participant, 'idPart'>;
export interface Logistics { idLog: number; description: string; reserve: boolean; prixUnit: number; quantite: number }
export type LogisticsInput = Omit<Logistics, 'idLog'>;
export interface EventLinks { idEvent: number; participantIds: number[]; logisticsIds: number[] }
export interface EventSummary { idEvent: number; participants: Participant[]; logistics: Logistics[]; reservedCost: number }
export interface HistoryItem { sequence: number; type: string; timestamp: string }
