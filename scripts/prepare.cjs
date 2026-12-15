const fs=require('node:fs');const {execFileSync}=require('node:child_process');
function cap(...args){execFileSync('npx',['cap',...args],{stdio:'inherit'});}
if(!fs.existsSync('ios/App/App.xcodeproj'))cap('add','ios');
cap('sync','ios');
const base='ios/App/App/Assets.xcassets/AppIcon.appiconset';
fs.mkdirSync(base,{recursive:true});fs.copyFileSync('scripts/AppIcon.png',base+'/AppIcon.png');
fs.writeFileSync(base+'/Contents.json',JSON.stringify({images:[{filename:'AppIcon.png',idiom:'universal',platform:'ios',size:'1024x1024'}],info:{author:'xcode',version:1}},null,2));
const p='ios/App/App.xcodeproj/project.pbxproj';let s=fs.readFileSync(p,'utf8');s=s.replace(/MARKETING_VERSION = [^;]+;/g,'MARKETING_VERSION = 2.3.1;').replace(/CURRENT_PROJECT_VERSION = [^;]+;/g,'CURRENT_PROJECT_VERSION = 1;');fs.writeFileSync(p,s);
