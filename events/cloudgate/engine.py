"""Events domain. Plans commit under a SQL Server revision guard; the server owns prices and admission."""
import copy,json,re,time,uuid
from urllib.parse import urlsplit

def encoded(v):return json.dumps(v,ensure_ascii=False,separators=(',',':'))
"""Native T-SQL builders, inlined into standalone workflow functions."""

def q(value):
    if value is None:
        return 'NULL'
    if isinstance(value, bool):
        return '1' if value else '0'
    if isinstance(value, (int, float)):
        return str(value)
    # Unicode data never introduces SQL syntax or Cloudgate selector tokens.
    return "CONVERT(nvarchar(max),0x" + str(value).encode('utf-16le').hex() + ")"

def identifier(value):
    import re
    if not re.fullmatch(r'[A-Za-z_][A-Za-z0-9_]*', value):
        raise ValueError('Invalid SQL identifier.')
    return '[' + value + ']'

def insert(table, record, ignore_key=None):
    target=identifier(table)
    columns=','.join(identifier(k) for k in record)
    values=','.join(q(v) for v in record.values())
    sql='INSERT INTO '+target+' ('+columns+') '
    if ignore_key:
        sql+='SELECT '+values+' WHERE NOT EXISTS (SELECT 1 FROM '+target+' WITH (UPDLOCK,HOLDLOCK) WHERE '+identifier(ignore_key)+'='+q(record[ignore_key])+');'
    else:
        sql+='VALUES ('+values+');'
    if 'Id' in record:
        sql='SET IDENTITY_INSERT '+target+' ON; '+sql+' SET IDENTITY_INSERT '+target+' OFF;'
    return sql

def update(table, record, where):
    return 'UPDATE '+identifier(table)+' SET '+','.join(identifier(k)+'='+q(v) for k,v in record.items())+' WHERE '+where+';'

def upsert(table, record, key, columns=None):
    changes={k:record[k] for k in (columns or record) if k!=key and k!='Id'}
    return update(table,changes,identifier(key)+'='+q(record[key]))+' IF @@ROWCOUNT=0 BEGIN '+insert(table,record)+' END;'

def transaction(statements, revision=None):
    body='\n'.join(statements)
    if revision is not None:
        body=("UPDATE [settings] WITH (UPDLOCK,HOLDLOCK) SET [value]=CONVERT(nvarchar(30),CONVERT(bigint,[value])+1) "
              "WHERE [key]=N'_revision' AND [value]="+q(str(revision))+";\n"
              "IF @@ROWCOUNT<>1 THROW 50001, 'The data changed. Refresh and try again.', 1;\n"+body)
    return ('SET NOCOUNT ON; SET XACT_ABORT ON; BEGIN TRY BEGIN TRANSACTION;\n'+body+
            '\nCOMMIT TRANSACTION; END TRY BEGIN CATCH IF XACT_STATE()<>0 ROLLBACK TRANSACTION; THROW; END CATCH;\n')

SNAPSHOT_LIMIT = 20000


def snapshot_sql(request=None):
    """Scope workflow reads before applying the guard against oversized results."""
    # A parameterless call supplies the complete diagnostic/test snapshot.
    op = request.get('op') if request is not None else None
    predicate = "1 = 1" if request is None else "[kind] <> N'audit'"
    extra = ""
    if op == 'catalog':
        # Summarize reservations in SQL so attendee details and individual
        # orders never need to be materialized for a public availability read.
        now = int(time.time())
        published = f"""[kind] = N'event' AND JSON_VALUE([data], '$.status') = N'published'
            AND CONVERT(bigint, JSON_VALUE([data], '$.ends')) > {now}"""
        current_event = f"JSON_VALUE([data], '$.event') IN (SELECT [ref] FROM [entities] WHERE {published})"
        predicate = f"({published}) OR ([kind] = N'tier' AND {current_event})"
        extra = f""", JSON_QUERY((
            SELECT JSON_VALUE([data], '$.event') AS [event],
                   JSON_VALUE([data], '$.tier') AS [tier],
                   SUM(CONVERT(bigint, JSON_VALUE([data], '$.quantity'))) AS [quantity]
            FROM [entities]
            WHERE [kind] = N'order' AND {current_event} AND (
                JSON_VALUE([data], '$.status') IN (N'confirmed', N'review', N'refunding')
                OR (JSON_VALUE([data], '$.status') = N'pending' AND (
                    NULLIF(JSON_VALUE([data], '$.payment_id'), N'') IS NOT NULL
                    OR CONVERT(bigint, JSON_VALUE([data], '$.expires')) > {now}
                ))
            )
            GROUP BY JSON_VALUE([data], '$.event'), JSON_VALUE([data], '$.tier')
            FOR JSON PATH
        )) AS [reservations]"""
    elif op == 'workspace':
        # Keep the original history for callers that omit pagination. Fetch
        # one extra row to determine whether another page is available.
        size = integer(request.get('audit_limit', SNAPSHOT_LIMIT), 0, SNAPSHOT_LIMIT)
        before = integer(request.get('audit_before', 2147483648), 1, 2147483648)
        if size:
            extra = f""", JSON_QUERY((
                SELECT TOP ({size + 1}) [Id], JSON_QUERY([data]) AS [record]
                FROM [entities] WHERE [kind] = N'audit' AND [Id] < {before}
                ORDER BY [Id] DESC FOR JSON PATH
            )) AS [activity]"""

    return f"""SELECT (SELECT
        JSON_QUERY((SELECT [key],[value] FROM [settings] FOR JSON PATH)) AS [settings],
        JSON_QUERY(COALESCE((
            SELECT N'[' + STRING_AGG([data], N',') WITHIN GROUP (ORDER BY [Id]) + N']'
            FROM (SELECT TOP ({SNAPSHOT_LIMIT + 1}) [Id], [data] FROM [entities]
                  WHERE {predicate} ORDER BY [Id]) AS bounded
        ), N'[]')) AS [entities] {extra}
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER) AS [snapshot];"""



def require(v,message):
    if not v:raise ValueError(message)
def text(v,limit=500):
    s=str(v or '').strip();require(len(s)<=limit,'Text is too long.');return s
def integer(v,lo=0,hi=100000000):
    require(not isinstance(v,bool),'Enter a whole number.')
    try:n=int(v)
    except (ValueError,TypeError,OverflowError):raise ValueError('Enter a whole number.')
    require(str(n)==str(v) or n==v,'Enter a whole number.');require(lo<=n<=hi,'Number outside allowed range.');return n
def asset(v):
    s=text(v,2048);u=urlsplit(s);local=u.hostname in ('localhost','127.0.0.1','::1') or (u.hostname or '').endswith('.localhost')
    require(not re.search(r'[\s\\<>]',s) and (not s or (s.startswith('/') and not s.startswith('//')) or (u.hostname and not u.username and not u.password and (u.scheme=='https' or (u.scheme=='http' and local)))),'Use an HTTPS URL or local asset path.');return s

class Engine:
    def __init__(self,snapshot,identity=None,now=None,internal=False):
        require(len(snapshot.get('entities', [])) <= SNAPSHOT_LIMIT, 'Workspace capacity reached. Export and archive history before continuing.')
        self.rows = copy.deepcopy(snapshot.get('entities',[]))
        self.reservations = snapshot.get('reservations')
        self.settings={r['key']:r['value'] for r in snapshot.get('settings',[])};self.user=identity or {};self.now=int(time.time()) if now is None else now;self.internal=internal;self.changed={};self.sql=[]
        self.uid=str(self.user.get('Id') or '') if self.user.get('IsActive') is True else '';self.role=str(self.user.get('Role','')).lower() if self.uid else ''
        if self.role not in ('admin','administrator','owner'):self.role='staff' if self.uid and any(r['user_id']==self.uid and r['active'] for r in self.all('staff')) else 'attendee' if self.uid else ''
    def all(self,kind):return [r for r in self.rows if r['kind']==kind]
    def get(self,ref,kind=None):
        r=next((x for x in self.rows if x['ref']==ref and (not kind or x['kind']==kind)),None);require(r,'Record not found.');return r
    def signed(self):require(self.uid,'Please sign in.')
    def isadmin(self):return self.role in ('admin','administrator','owner')
    def admin(self):require(self.isadmin(),'Administrator access required.')
    def admission(self,event):require(self.isadmin() or any(s['user_id']==self.uid and s['active'] and event in s['events'] for s in self.all('staff')),'You are not assigned to this event.')
    def expected(self,r,d):require(d.get('version')==r['version'],'This record changed. Refresh before saving.')
    def save(self,kind,values,old=None):
        r=dict(old or {},**values);r.update(kind=kind,ref=old['ref'] if old else kind[:3].upper()+'-'+uuid.uuid4().hex[:16],version=(old or {}).get('version',0)+1,updated=self.now);r.setdefault('created',self.now);r.setdefault('owner','')
        if old:self.rows[self.rows.index(old)]=r
        else:self.rows.append(r)
        self.changed[r['ref']]=r;return r
    def audit(self,r,action):self.save('audit',dict(entity=r['ref'],action=action,actor=self.uid or 'worker'))
    def public_settings(self):return {k:v for k,v in self.settings.items() if not k.startswith(('_','smtp_'))}
    def mail(self,o,subject,body,key):
        if o.get('email') and not any(x.get('dedupe')==key for x in self.all('message')):self.save('message',dict(recipient=o['email'],subject=subject,body=body,dedupe=key,status='queued',attempts=0,due=self.now))
    def held(self,o):return o['status'] in ('confirmed','review','refunding') or (o['status']=='pending' and (o.get('payment_id') or o['expires']>self.now))
    def used(self, event, tier=None, exclude=None):
        if self.reservations is not None:
            return sum(row['quantity'] for row in self.reservations
                       if row['event'] == event and (not tier or row['tier'] == tier))
        return sum(o['quantity'] for o in self.all('order')
                   if o['event'] == event and (not tier or o['tier'] == tier)
                   and o['ref'] != exclude and self.held(o))
    def event_public(self,e):
        tiers=[dict(t,available=max(0,min(t['capacity']-self.used(e['ref'],t['ref']),e['capacity']-self.used(e['ref'])))) for t in self.all('tier') if t['event']==e['ref'] and t['active']]
        return dict(e,tiers=tiers,available=max(0,e['capacity']-self.used(e['ref'])))
    def order(self,ref):
        self.signed();o=self.get(ref,'order');require(o['owner']==self.uid or self.isadmin(),'Record not found.');return o
    def issue(self,o):
        if any(t['order']==o['ref'] for t in self.all('ticket')):return
        e=self.get(o['event'],'event')
        for i in range(o['quantity']):self.save('ticket',dict(order=o['ref'],event=e['ref'],tier=o['tier_name'],title=o['title'],starts=e['starts'],ends=e['ends'],venue=e['venue'],owner=o['owner'],name=o['attendees'][i],email=o['email'],code=uuid.uuid4().hex+uuid.uuid4().hex[:8],status='valid',checked_in=0))
        self.mail(o,'Your tickets for '+o['title'],'Your booking is confirmed. Open My tickets on our website to view your QR admission passes. Booking '+o['ref']+'.','tickets-'+o['ref'])
    def dispatch(self,d):
        op=d.get('op','catalog');require(not op.startswith('_') or self.internal,'Internal operation denied.')
        if op=='catalog':return dict(settings=self.public_settings(),events=[self.event_public(e) for e in self.all('event') if e['status']=='published' and e['ends']>self.now])
        if op=='workspace':
            self.signed();assigned=[e for s in self.all('staff') if s['user_id']==self.uid and s['active'] for e in s['events']];records=[]
            for r in self.rows:
                if self.isadmin():records.append(r)
                elif self.role=='staff' and (r['kind']=='event' and r['ref'] in assigned or r['kind']=='ticket' and r['event'] in assigned):records.append({k:v for k,v in r.items() if k not in ('code','email')})
                elif r.get('owner')==self.uid and r['kind'] in ('order','ticket','waitlist','refund'):records.append({k:v for k,v in r.items() if k not in ('provider','payment_id')})
            return dict(records=records,settings=self.public_settings(),role=self.role,identity=dict(id=self.uid,name=self.user.get('Name',''),email=self.user.get('Email','')),services=[dict(e,name=e['title'],active=e['status']=='published') for e in self.all('event')] if self.isadmin() else [],staff=self.all('staff') if self.isadmin() else [],mediaReferences=[])
        if op=='event-save':
            self.admin();old=self.get(d['ref'],'event') if d.get('ref') else None
            if old:self.expected(old,d);require(old['status']!='cancelled','Cancelled events cannot be edited.')
            title=text(d.get('title'),160);require(title,'Event title is required.');starts=integer(d['starts'],self.now+60,4102444800);ends=integer(d['ends'],starts+60,4102444800);capacity=integer(d.get('capacity'),1,100000)
            require(not old or capacity>=self.used(old['ref']),'Capacity is below current reservations.');currency=text(d.get('currency','USD'),3).upper();require(re.fullmatch('[A-Z]{3}',currency),'Enter a three-letter currency.')
            if old and any(o['event']==old['ref'] for o in self.all('order')):require(currency==old['currency'],'Currency cannot change after reservations.')
            r=self.save('event',dict(title=title,summary=text(d.get('summary'),300),description=text(d.get('description'),12000),category=text(d.get('category','Experiences'),80),venue=text(d.get('venue'),180),address=text(d.get('address'),500),starts=starts,ends=ends,capacity=capacity,currency=currency,image_url=asset(d.get('image_url')),organiser=text(d.get('organiser'),120),refund_policy=text(d.get('refund_policy'),3000),accessibility=text(d.get('accessibility'),2000),status=old['status'] if old else 'draft'),old)
            if old and any(old.get(k)!=r.get(k) for k in ('title','starts','ends','venue','address')):
                for ticket in self.all('ticket'):
                    if ticket['event']==r['ref']:self.save('ticket',dict(title=r['title'],starts=r['starts'],ends=r['ends'],venue=r['venue']),ticket)
                for order in self.all('order'):
                    if order['event']==r['ref'] and order['status'] in ('confirmed','pending'):self.mail(order,'Event details updated: '+r['title'],'The organiser updated the event details. Check the event page and your tickets for the latest time and venue.','event-update-'+order['ref']+'-'+str(r['version']))
            self.audit(r,'event-saved');return r
        if op=='tier-save':
            self.admin();e=self.get(d['event'],'event');require(e['status']!='cancelled','Event cancelled.');old=self.get(d['ref'],'tier') if d.get('ref') else None
            if old:require(old['event']==e['ref'],'Event mismatch.');self.expected(old,d)
            name=text(d.get('name'),100);require(name,'Ticket name is required.');capacity=integer(d['capacity'],1,e['capacity']);require(not old or capacity>=self.used(e['ref'],old['ref']),'Capacity is below current reservations.')
            r=self.save('tier',dict(event=e['ref'],name=name,description=text(d.get('description'),1000),price=integer(d.get('price',0)),capacity=capacity,sale_start=integer(d.get('sale_start',self.now),0,4102444800),sale_end=integer(d.get('sale_end',e['starts']),self.now+1,e['ends']),max_per_order=integer(d.get('max_per_order',6),1,20),active=bool(d.get('active',True))),old);require(r['sale_start']<r['sale_end'],'Sales must end after they start.');self.audit(r,'tier-saved');return r
        if op in ('event-publish','event-archive','event-cancel'):
            self.admin();e=self.get(d['ref'],'event');self.expected(e,d)
            if op=='event-archive':require(e['status']!='cancelled','Cancelled events cannot be reopened.')
            if op=='event-publish':
                require(e['status']!='cancelled' and e['starts']>self.now,'Event cannot be published.');require(e['summary'] and e['description'] and e['venue'] and e['organiser'],'Add summary, description, venue and organiser.');require(any(t['event']==e['ref'] and t['active'] for t in self.all('tier')),'Add an active ticket tier.')
            if op=='event-cancel':
                for t in self.all('ticket'):
                    if t['event']==e['ref'] and t['status']=='valid':self.save('ticket',dict(status='void'),t)
                for o in self.all('order'):
                    if o['event']==e['ref'] and o['status'] in ('confirmed','pending'):self.mail(o,'Event cancelled: '+e['title'],'The organiser cancelled this event. Paid bookings will be reviewed for refunds. Contact the organiser for help.','cancelled-'+o['ref'])
            r=self.save('event',dict(status={'event-publish':'published','event-archive':'archived','event-cancel':'cancelled'}[op]),e);self.audit(r,op);return r
        if op=='reserve':
            self.signed();key=text(d.get('request_key'),96);require(len(key)>=16,'Reservation key is required.');old=next((o for o in self.all('order') if o['owner']==self.uid and o['request_key']==key),None)
            if old:require(old['tier']==d['tier'] and old['quantity']==integer(d['quantity'],1,20),'Reservation key was used for another selection.');return old
            t=self.get(d['tier'],'tier');e=self.get(t['event'],'event');require(e['status']=='published' and e['starts']>self.now and t['active'] and t['sale_start']<=self.now<t['sale_end'],'Ticket sales are closed.');quantity=integer(d.get('quantity'),1,t['max_per_order']);require(self.used(e['ref'])+quantity<=e['capacity'] and self.used(e['ref'],t['ref'])+quantity<=t['capacity'],'Not enough tickets available. Choose fewer tickets.')
            names=d.get('attendees',[]);require(isinstance(names,list) and len(names)==quantity and all(text(n,120) for n in names),'Provide a name for every attendee.');email=text(self.user.get('Email'),256);require(re.fullmatch(r'[^\s@]+@[^\s@]+\.[^\s@]+',email),'Your account needs a valid email address.')
            o=self.save('order',dict(event=e['ref'],tier=t['ref'],tier_name=t['name'],title=e['title'],owner=self.uid,name=text(self.user.get('Name'),120),email=email,attendees=[text(n,120) for n in names],quantity=quantity,amount=quantity*t['price'],currency=e['currency'],request_key=key,status='pending' if t['price'] else 'confirmed',expires=self.now+900))
            if not t['price']:self.issue(o)
            self.audit(o,'reserved');return o
        if op=='order-cancel':
            o=self.order(d['ref']);require(o['status']=='pending' and not o.get('payment_id'),'Only an unpaid reservation without an open checkout can be released.');r=self.save('order',dict(status='cancelled'),o);self.audit(r,'reservation-released');return r
        if op=='waitlist-join':
            self.signed();e=self.get(d['event'],'event');require(e['status']=='published' and e['starts']>self.now,'Event unavailable.');r=next((w for w in self.all('waitlist') if w['event']==e['ref'] and w['owner']==self.uid),None)
            return r or self.save('waitlist',dict(event=e['ref'],title=e['title'],owner=self.uid,name=text(self.user.get('Name'),120),email=text(self.user.get('Email'),256),status='waiting'))
        if op=='waitlist-notify':
            self.admin();w=self.get(d['ref'],'waitlist');e=self.get(w['event'],'event');require(e['status']=='published' and e['starts']>self.now and self.used(e['ref'])<e['capacity'],'No available event capacity.');self.mail(w,'Tickets may be available: '+e['title'],'Visit the event page to check current availability. This email does not reserve a ticket.','waitlist-'+w['ref']);return self.save('waitlist',dict(status='notified'),w)
        if op=='check-in':
            self.signed();self.admission(d['event']);e=self.get(d['event'],'event');require(e['status'] in ('published','archived'),'Event is cancelled or not published.');require(e['starts']-86400<=self.now<=e['ends']+43200,'Check-in opens 24 hours before the event and closes 12 hours after it ends.')
            code=text(d.get('code'),100);t=next((t for t in self.all('ticket') if (t['code']==code or t['ref']==code) and t['event']==e['ref']),None);require(t,'Ticket not found for this event.');require(t['status']=='valid','Ticket is void or refunded.')
            if t['checked_in']:return dict(ok=False,duplicate=True,name=t['name'],checked_in=t['checked_in'],ref=t['ref'])
            r=self.save('ticket',dict(checked_in=self.now,checked_by=self.uid),t);self.audit(r,'checked-in');return dict(ok=True,name=r['name'],tier=r['tier'],ref=r['ref'])
        if op=='check-in-undo':
            self.admin();t=self.get(d['ref'],'ticket');self.expected(t,d);r=self.save('ticket',dict(checked_in=0,checked_by=''),t);self.audit(r,'check-in-reversed');return r
        if op=='staff-save':
            self.admin();old=self.get(d['ref'],'staff') if d.get('ref') else None
            if old:self.expected(old,d)
            uid=text(d.get('user_id'),100);name=text(d.get('name'),100);require(uid and name,'Name and Cloudgate user ID are required.');events=d.get('events',[]);require(isinstance(events,list) and len(events)<=100,'Invalid event assignments.')
            for e in events:self.get(e,'event')
            r=self.save('staff',dict(user_id=uid,name=name,events=events,active=bool(d.get('active',True))),old);self.audit(r,'staff-saved');return r
        if op=='settings':
            self.admin()
            for k,v in d.get('values',{}).items():
                if k not in self.public_settings():continue
                v=text(v,12000)
                if k.endswith('_url'):v=asset(v)
                if k.startswith('theme_'):require(re.fullmatch('#[0-9a-fA-F]{6}',v),'Use a six-digit hex colour.')
                self.sql.append(upsert('settings',dict(key=k,value=v),'key',['value']))
            self.audit(dict(ref='settings'),'settings-saved');return dict(ok=True)
        if op in ('checkout-prepare','payment-prepare','_checkout-save','_payment-apply','refund-prepare','_refund-claim','_refund-apply'):return self.payments(op,d)
        if op=='_mail-claim':
            token=uuid.uuid4().hex;items=[]
            for m in self.all('message'):
                if m['status'] in ('queued','sending') and m.get('due',0)<=self.now and m.get('lease_until',0)<=self.now and m['attempts']<5:
                    items.append(self.save('message',dict(status='sending',lease=token,lease_until=self.now+300,attempts=m['attempts']+1),m))
                    if len(items)==5:break
            return dict(token=token,messages=items)
        if op=='_mail-result':
            for result in d.get('results',[]):
                m=self.get(result['ref'],'message')
                if m.get('lease')!=d.get('token') or m['status']!='sending':continue
                self.save('message',dict(status='sent' if result['sent'] else 'failed' if m['attempts']>=5 else 'queued',lease_until=0,due=self.now+60*2**m['attempts']),m)
            return dict(ok=True)
        raise ValueError('Unknown operation.')

    def payments(self,op,d):
        if op in ('checkout-prepare','payment-prepare','_checkout-save','_payment-apply'):
            o=self.get(d['ref'],'order');e=self.get(o['event'],'event')
            if not self.internal:self.order(o['ref'])
            if op=='checkout-prepare':require(o['status']=='pending' and (o.get('payment_id') or o['expires']>self.now) and e['status']=='published','Reservation expired or no longer payable.');return dict(o,url=self.settings.get('website_url',''))
            if op=='payment-prepare':require(o.get('payment_id'),'Checkout not started.');return o
            if op=='_checkout-save':
                pid=text(d.get('payment_id'),100);url=asset(d.get('payment_url'));require(pid and url.startswith('https://'),'Wallet did not return a secure checkout.');require(not o.get('payment_id') or pid==o['payment_id'],'Checkout identity changed.')
                if o.get('payment_id')==pid:return dict(payment_url=o['payment_url'],ref=o['ref'])
                require(o['status']=='pending','Reservation no longer pending.')
                # A wallet request can outlive the reservation. Keep its identity for reconciliation,
                # but never issue tickets against capacity taken by another reservation.
                review=self.used(e['ref'],exclude=o['ref'])+o['quantity']>e['capacity'] or self.used(e['ref'],o['tier'],o['ref'])+o['quantity']>self.get(o['tier'],'tier')['capacity']
                self.save('order',dict(payment_id=pid,payment_url=url,status='review' if review else 'pending'),o);return dict(payment_url=url,ref=o['ref'])
            p=d.get('provider',{});require(str(p.get('Id'))==o.get('payment_id') and p.get('GrossAmount')==o['amount'] and str(p.get('Currency','')).upper()==o['currency'],'Wallet payment details do not match.')
            if o['status'] in ('confirmed','refunding','refunded'):return dict(status='succeeded',ref=o['ref'])
            if p.get('Status') in (2,3) and not o.get('paid'):
                status='failed' if p['Status']==2 else 'expired';self.save('order',dict(status=status,last_checked=self.now),o);self.audit(o,'payment-'+status);return dict(status=status,ref=o['ref'])
            if p.get('Status')!=1:self.save('order',dict(last_checked=self.now),o);return dict(status='pending',ref=o['ref'])
            review=o['status'] in ('review','failed','expired','cancelled') or e['status']=='cancelled' or self.now>e['ends']
            r=self.save('order',dict(status='review' if review else 'confirmed',paid=self.now,last_checked=self.now),o)
            if not review:self.issue(r)
            else:self.mail(r,'Your booking needs organiser review','Payment was received, but tickets could not be issued. The organiser will review your booking '+r['ref']+'.','review-'+r['ref'])
            self.audit(r,'payment-verified');return dict(status='review' if review else 'succeeded',ref=r['ref'])
        if op=='refund-prepare':
            self.admin();o=self.get(d['ref'],'order');key=text(d.get('request_key'),96);require(len(key)>=16,'Refund key is required.');existing=next((r for r in self.all('refund') if r['request_key']==key),None)
            if existing:require(existing['order']==o['ref'],'Refund key mismatch.');return existing
            require(o.get('paid') and o['status'] in ('confirmed','review'),'Only verified payments can be refunded.');require(not any(t['order']==o['ref'] and t['checked_in'] for t in self.all('ticket')),'Reverse check-in before refunding an admitted ticket.');require(not any(r['order']==o['ref'] and r['status']!='failed' for r in self.all('refund')),'A refund already exists.');return dict(order=o['ref'],payment_id=o['payment_id'],owner=o['owner'],amount=o['amount'],currency=o['currency'],request_key=key,previous_status=o['status'])
        if op=='_refund-claim':
            v=d['prepared'];r=next((r for r in self.all('refund') if r['request_key']==v['request_key']),None)
            if r:return r
            o=self.get(v['order'],'order');require(o['status'] in ('confirmed','review'),'Order no longer refundable.');require(not any(t['order']==o['ref'] and t['checked_in'] for t in self.all('ticket')),'Ticket has been admitted.');require(not any(r['order']==o['ref'] and r['status']!='failed' for r in self.all('refund')),'A refund already exists.')
            self.save('order',dict(status='refunding'),o)
            for t in self.all('ticket'):
                if t['order']==o['ref'] and t['status']=='valid':self.save('ticket',dict(status='refund_pending'),t)
            return self.save('refund',dict(v,status='pending'))
        r=next((r for r in self.all('refund') if r['request_key']==d['request_key']),None);require(r,'Refund not found.');p=d['provider'];require(str(p.get('PaymentId'))==r['payment_id'] and p.get('Amount')==r['amount'] and str(p.get('Currency','')).upper()==r['currency'] and p.get('IdempotencyKey')=='events-refund-'+r['request_key'],'Refund response does not match.');status=str(p.get('Status','')).lower();require(status in ('succeeded','pending','failed','submitting','reconciliation_required'),'Unknown refund state.')
        if r['status']=='succeeded':return r
        if status in ('succeeded','failed'):
            if status=='succeeded':require(p.get('RefundId'),'Refund ID missing.')
            o=self.get(r['order'],'order');self.save('order',dict(status='refunded' if status=='succeeded' else r['previous_status']),o)
            for t in self.all('ticket'):
                if t['order']==o['ref'] and t['status']=='refund_pending':self.save('ticket',dict(status='refunded' if status=='succeeded' else 'void' if self.get(o['event'],'event')['status']=='cancelled' else 'valid'),t)
            if status=='succeeded':self.mail(o,'Refund confirmed','Your event booking has been refunded. Admission tickets are no longer valid.','refunded-'+r['ref'])
        result=self.save('refund',dict(status=status,provider_id=p.get('RefundId','')),r);self.audit(result,'refund-'+status);return result

def plan(snapshot,request,identity=None,now=None,internal=False):
    e=Engine(snapshot,identity,now,internal)
    result=e.dispatch(request)
    if snapshot.get('activity') and e.isadmin():
        size = integer(request.get('audit_limit', SNAPSHOT_LIMIT), 0, SNAPSHOT_LIMIT)
        page = snapshot['activity'][:size]
        result['records'].extend(row['record'] for row in reversed(page))
        if page and len(snapshot['activity']) > size:
            result['next_audit_before'] = page[-1]['Id']
    writes=list(e.sql)
    for r in e.changed.values():
        writes.append(upsert('entities',dict(kind=r['kind'],ref=r['ref'],owner=r['owner'],version=r['version'],data=encoded(r)),'ref'))
    sql=transaction(writes,e.settings.get('_revision','0')) if writes else ''
    return sql+'SELECT '+q(encoded(result))+' AS result;',result
