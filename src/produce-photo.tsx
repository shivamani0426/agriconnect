import React,{useEffect,useRef,useState} from 'react';
import {client,result} from './api';
import {ProduceArt} from './ui';
export function ProducePhoto({lotId,crop,alt,hasPhoto,path:ownedPath}:{lotId:string;crop:string;alt:string;hasPhoto:boolean;path?:string}){
 const container=useRef<HTMLDivElement>(null);
 const [url,setUrl]=useState(''),[failed,setFailed]=useState(false),[retry,setRetry]=useState(false);
 useEffect(()=>{
  setUrl('');setFailed(false);
  if(!hasPhoto)return;
  let active=true;
  async function load(){
   try{
    const path=ownedPath??await result(client().rpc('v2_photo_path',{p_id:lotId}));
    if(!active)return;
    if(!path)throw new Error('Photo unavailable');
    const data=await result(client().storage.from('v2-produce-photos').createSignedUrl(path,120));
    if(!data?.signedUrl)throw new Error('Photo unavailable');
    if(active)setUrl(data.signedUrl);
   }catch{if(active)setFailed(true);}
  }
  const node=container.current;
  if(!node||typeof IntersectionObserver==='undefined'){
   void load();
   return ()=>{active=false;};
  }
  const observer=new IntersectionObserver(entries=>{
   if(!entries.some(entry=>entry.isIntersecting))return;
   observer.disconnect();
   void load();
  },{rootMargin:'300px'});
  observer.observe(node);
  return ()=>{active=false;observer.disconnect();};
 },[lotId,hasPhoto,ownedPath,retry]);
 return <div ref={container}>{hasPhoto&&url&&!failed?
  <img className="crop-photo" src={url} alt={alt} onError={()=>{
   if(retry)setFailed(true);
   else{setUrl('');setRetry(true);}
  }}/>:
  <><ProduceArt crop={crop}/>{(!hasPhoto||failed)&&<small>{hasPhoto?'Photo unavailable · illustration':'Illustration · no farmer photo'}</small>}</>
 }</div>;
}
