-- Run against the same database snapshot as the marketplace records.
select distinct photo_path
from private.v2_lots
where photo_path is not null
order by photo_path;
