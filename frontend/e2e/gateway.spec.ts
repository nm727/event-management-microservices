import { test, expect, request as requestFactory } from '@playwright/test';
test('real Gateway CQRS, legacy CRUD and Feign workspace',async({page,request})=>{
 const suffix=Date.now().toString();const name='KAN16 '+suffix;
 let participantId=0,logisticsId=0,eventId=0,legacyId=0,aggregateId='';
 const mutations:string[]=[];const consoleErrors:string[]=[];
 page.on('pageerror',e=>consoleErrors.push(e.message));
 page.on('request',r=>{if(['PUT','DELETE'].includes(r.method()))mutations.push(r.method()+' '+new URL(r.url()).pathname)});
 page.on('dialog',dialog=>dialog.accept());
 const api='http://127.0.0.1:8080/api';
 const row=(text:string)=>page.getByRole('row').filter({hasText:text});
 try{
  await page.goto('/participants');
  await page.getByRole('button',{name:'Add participant',exact:true}).click();
  await page.getByLabel('Surname',{exact:true}).fill(name);await page.getByLabel('First name',{exact:true}).fill('Demo');
  const createdParticipant=page.waitForResponse(r=>r.url().endsWith('/api/participants')&&r.request().method()==='POST');
  await page.getByRole('button',{name:'Save participant',exact:true}).click();participantId=(await (await createdParticipant).json()).idPart;
  await expect(row(name)).toContainText('ORGANISATEUR');
  await row(name).getByRole('button',{name:'Edit',exact:true}).click();await page.getByRole('combobox',{name:'Role',exact:true}).selectOption('ANIMATEUR');
  await page.getByRole('button',{name:'Save participant',exact:true}).click();await expect(row(name)).toContainText('ANIMATEUR');

  await page.getByRole('navigation').getByRole('link',{name:/Logistics/}).click();
  await page.getByRole('button',{name:'Add item',exact:true}).click();await page.getByLabel('Description',{exact:true}).fill(name);
  await page.getByLabel('Unit price').fill('120.50');await page.getByLabel('Quantity').fill('2');
  const createdLogistics=page.waitForResponse(r=>r.url().endsWith('/api/logistics')&&r.request().method()==='POST');
  await page.getByRole('button',{name:'Save item',exact:true}).click();logisticsId=(await (await createdLogistics).json()).idLog;
  await expect(row(name)).toContainText('Reserved');

  await page.getByRole('navigation').getByRole('link',{name:/Events/}).click();
  await page.getByRole('button',{name:'Create event',exact:true}).click();await page.getByLabel('Description',{exact:true}).fill(name);
  await page.getByLabel('Start date').fill('2027-01-15');await page.getByLabel('End date').fill('2027-01-16');
  const createdEvent=page.waitForResponse(r=>r.url().endsWith('/api/events/cqrs/commands')&&r.request().method()==='POST');
  await page.getByRole('button',{name:'Save event',exact:true}).click();aggregateId=(await (await createdEvent).json()).aggregateId;
  await expect(row(name)).toContainText('CQRS',{timeout:35000});
  eventId=Number((await row(name).getByRole('link',{name,exact:true}).getAttribute('href'))!.split('/').pop());
  await row(name).getByRole('link',{name,exact:true}).click();
  await page.locator('select[name="participantId"]').selectOption({label:'Demo '+name+' | ANIMATEUR'});
  await page.getByRole('button',{name:'Assign participant',exact:true}).click();await expect(page.getByText('Assignment saved.',{exact:true})).toBeVisible();
  await page.locator('select[name="logisticsId"]').selectOption({label:name+' | reserved'});
  await page.getByRole('button',{name:'Assign logistics',exact:true}).click();
  await expect(page.getByTestId('reserved-cost')).toHaveText('241.00',{timeout:15000});
  await page.getByRole('button',{name:'View history',exact:true}).click();await expect(page.getByRole('cell',{name:'Created',exact:true})).toBeVisible();
  await page.screenshot({path:'../target/kan16-desktop.png',fullPage:true});
  await page.setViewportSize({width:390,height:844});
  expect(await page.evaluate(()=>document.documentElement.scrollWidth<=window.innerWidth+1)).toBeTruthy();
  await page.screenshot({path:'../target/kan16-mobile.png',fullPage:true});await page.setViewportSize({width:1440,height:1000});

  await page.getByRole('navigation').getByRole('link',{name:/Logistics/}).click();
  await row(name).getByRole('button',{name:'Edit',exact:true}).click();await page.getByLabel('Unit price').fill('150.25');
  await page.getByRole('button',{name:'Save item',exact:true}).click();await expect(row(name)).toContainText('150.25');
  await page.goto('/events/'+eventId);await expect(page.getByTestId('reserved-cost')).toHaveText('300.50',{timeout:15000});
  await page.getByRole('navigation').getByRole('link',{name:/Events/}).click();
  await row(name).getByRole('button',{name:'Edit',exact:true}).click();await page.getByLabel('Description',{exact:true}).fill(name+' updated');
  await page.getByRole('button',{name:'Save event',exact:true}).click();await expect(row(name+' updated')).toBeVisible({timeout:35000});
  await row(name+' updated').getByRole('link').click();await page.getByRole('button',{name:'View history',exact:true}).click();
  await expect(page.getByRole('cell',{name:'Updated',exact:true})).toBeVisible();
  await page.getByRole('navigation').getByRole('link',{name:/Events/}).click();
  await row(name+' updated').getByRole('button',{name:'Delete',exact:true}).click();await expect(row(name+' updated')).toHaveCount(0,{timeout:35000});
  expect(mutations).toContain('PUT /api/events/cqrs/commands/'+aggregateId);
  expect(mutations).toContain('DELETE /api/events/cqrs/commands/'+aggregateId);
  expect(mutations).not.toContain('PUT /api/events/'+eventId);expect(mutations).not.toContain('DELETE /api/events/'+eventId);
  expect((await request.get(api+'/participants/'+participantId)).status()).toBe(200);
  expect((await request.get(api+'/logistics/'+logisticsId)).status()).toBe(200);

  await page.getByRole('button',{name:'Create event',exact:true}).click();await page.getByLabel('Description',{exact:true}).fill(name+' legacy');
  await page.getByLabel('Start date').fill('2027-01-15');await page.getByLabel('End date').fill('2027-01-16');await page.getByRole('combobox',{name:'Workflow',exact:true}).selectOption('legacy');
  const createdLegacy=page.waitForResponse(r=>r.url().endsWith('/api/events')&&r.request().method()==='POST');
  await page.getByRole('button',{name:'Save event',exact:true}).click();legacyId=(await (await createdLegacy).json()).idEvent;
  await expect(row(name+' legacy')).toContainText('Legacy');await row(name+' legacy').getByRole('button',{name:'Edit',exact:true}).click();
  await page.getByLabel('Description',{exact:true}).fill(name+' legacy edited');await page.getByRole('button',{name:'Save event',exact:true}).click();
  await expect(row(name+' legacy edited')).toBeVisible();await row(name+' legacy edited').getByRole('button',{name:'Delete',exact:true}).click();
  await expect(row(name+' legacy edited')).toHaveCount(0);expect(mutations).toContain('PUT /api/events/'+legacyId);
  for(const route of ['participants','logistics']){
   await page.goto('/'+route);await row(name).getByRole('button',{name:'Delete',exact:true}).click();await expect(row(name)).toHaveCount(0);
  }
  expect(consoleErrors).toEqual([]);
 }finally{
  test.setTimeout(test.info().timeout + 30000);
 const cleanup = await requestFactory.newContext({timeout:5000});
 // Delete only IDs created by this test, including after a failed UI assertion.
  if(aggregateId)await cleanup.delete(api+'/events/cqrs/commands/'+aggregateId);
  if(legacyId)await cleanup.delete(api+'/events/'+legacyId);
  if(participantId)await cleanup.delete(api+'/participants/'+participantId);
  if(logisticsId)await cleanup.delete(api+'/logistics/'+logisticsId);
 await cleanup.dispose();
 }
});
