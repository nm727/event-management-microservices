import { defineConfig } from '@playwright/test';
export default defineConfig({
 testDir:'./e2e',timeout:180000,workers:1,fullyParallel:false,
 outputDir:'../target/kan16-browser',
 reporter:[['list'],['json',{outputFile:'../target/kan16-browser-results.json'}]],
 use:{actionTimeout:15000,baseURL:'http://127.0.0.1:4200',headless:true,viewport:{width:1440,height:1000},trace:'retain-on-failure',screenshot:'only-on-failure'},
 webServer:{command:'npm run start',url:'http://127.0.0.1:4200',reuseExistingServer:false,timeout:120000}
});