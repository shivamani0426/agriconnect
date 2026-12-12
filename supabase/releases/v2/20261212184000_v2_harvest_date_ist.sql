-- Harvest dates follow the marketplace calendar, independent of the database session.
alter function private.v2_publish_lot(text,text,date,integer,numeric,uuid,text)
 set timezone to 'Asia/Kolkata';
alter function private.v2_wa_produce_details(text)
 set timezone to 'Asia/Kolkata';
alter function private.v2_wa_publish_prompt(uuid,text,text)
 set timezone to 'Asia/Kolkata';
