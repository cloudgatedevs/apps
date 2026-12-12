"""Exercise the scoped query nodes in the packaged workflows."""
import json
import time
import unittest

from test_payment_workflows import ADMIN, CUSTOMER, NativeGraph


class ScopedSnapshotTests(unittest.TestCase):
    def graph(self, app):
        graph = NativeGraph(app)
        self.addCleanup(graph.db.close)
        return graph

    def test_activity_pages_do_not_block_writes_or_public_reads(self):
        for app, limit in (('jobs', 10000), ('courses', 20000), ('events', 20000)):
            with self.subTest(app=app):
                graph = self.graph(app)
                graph.db.execute("""
                    WITH digits(n) AS (
                        SELECT n FROM (VALUES (0),(1),(2),(3),(4),(5),(6),(7),(8),(9)) d(n)
                    ), history AS (
                        SELECT TOP (?) ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS n
                        FROM digits a CROSS JOIN digits b CROSS JOIN digits c
                        CROSS JOIN digits d CROSS JOIN digits e
                    )
                    INSERT INTO entities(kind,ref,owner,version,data)
                    SELECT 'audit', CONCAT('history-', n), '', 1,
                        CONCAT('{"kind":"audit","ref":"history-', n, '"}')
                    FROM history
                """, (limit + 1,))
                graph.run('settings', {'op': 'settings', 'values': {'name': 'Test workspace'}}, ADMIN)
                self.assertEqual(graph.run('catalog', {'op': 'catalog'}, {})['settings']['name'], 'Test workspace')
                request = {'op': 'workspace', 'audit_limit': 2}
                first = graph.run('workspace', request, ADMIN)
                older = graph.run('workspace', dict(request, audit_before=first['next_audit_before']), ADMIN)
                pages = [[r['ref'] for r in page['records'] if r['kind'] == 'audit']
                         for page in (first, older)]
                self.assertEqual([len(page) for page in pages], [2, 2])
                self.assertTrue(set(pages[0]).isdisjoint(pages[1]))
                customer = graph.run('workspace', request, CUSTOMER)
                self.assertNotIn('next_audit_before', customer)
                self.assertFalse(any(r['kind'] == 'audit' for r in customer['records']))
                without_history = graph.run('workspace', dict(request, audit_limit=0), ADMIN)
                self.assertFalse(any(r['kind'] == 'audit' for r in without_history['records']))

    def test_academy_current_release_and_certificate(self):
        graph = self.graph('courses')
        catalog = graph.run('catalog', {'op': 'catalog'}, {})
        course = next(c for c in catalog['courses'] if any(l['preview'] for l in c['lessons']))
        lesson = next(l for l in course['lessons'] if l['preview'])
        preview = graph.run('catalog', dict(op='preview-lesson', course=course['ref'], lesson=lesson['ref']), {})
        self.assertEqual(preview['ref'], lesson['ref'])
        certificate = dict(kind='certificate', ref='cert', code='abc123', name='Learner',
                           title='Course', issuer='School', issued=1, status='valid')
        graph.db.execute("INSERT INTO entities(kind,ref,owner,version,data) VALUES ('certificate','cert','2',1,?)",
                         (json.dumps(certificate),))
        verified = graph.run('catalog', dict(op='certificate-verify', code='abc123'), {})
        self.assertEqual(verified['name'], 'Learner')
        with self.assertRaisesRegex(ValueError, 'Certificate not found'):
            graph.run('catalog', dict(op='certificate-verify', code='other'), {})

    def test_sample_events_and_ticket_windows_are_relative_to_install_time(self):
        installed_after = int(time.time())
        graph = self.graph('events')
        events = graph.run('catalog', {'op': 'catalog'}, {})['events']
        self.assertEqual(len(events), 3)
        for event, days in zip(sorted(events, key=lambda row: row['starts']), (2, 14, 21)):
            self.assertGreaterEqual(event['created'], installed_after - 5)
            self.assertLessEqual(event['created'], int(time.time()) + 5)
            self.assertEqual(event['starts'], event['created'] + days * 86400)
            self.assertEqual(event['ends'], event['starts'] + 14400)
            self.assertTrue(event['tiers'])
            for tier in event['tiers']:
                self.assertEqual(tier['sale_start'], event['created'])
                self.assertEqual(tier['sale_end'], event['starts'])

    def test_event_catalog_counts_holds_across_tiers_and_ignores_expired_orders(self):
        graph = self.graph('events')
        now = int(time.time())
        event = graph.run('events', dict(op='event-save', title='Capacity test', summary='Test',
                          description='Test', venue='Venue', organiser='Host', starts=now+3600,
                          ends=now+7200, capacity=10, currency='USD'))
        tiers = [graph.run('events', dict(op='tier-save', event=event['ref'], name=name,
                           price=100, capacity=7)) for name in ('General', 'Early')]
        graph.run('events', dict(op='event-publish', ref=event['ref'], version=event['version']))
        cases = [('confirmed', 0, '', 0), ('pending', 0, '', 600), ('pending', 1, 'paid-id', -60),
                 ('pending', 1, '', -60), ('refunding', 1, '', 0), ('review', 1, '', 0),
                 ('cancelled', 0, '', 0)]
        for index, (status, tier, payment, offset) in enumerate(cases):
            order = dict(kind='order', ref=f'order-{index}', event=event['ref'], tier=tiers[tier]['ref'],
                         status=status, quantity=1, expires=now+offset, payment_id=payment)
            graph.db.execute("INSERT INTO entities(kind,ref,owner,version,data) VALUES ('order',?,'2',1,?)",
                             (order['ref'], json.dumps(order)))
        catalog = graph.run('catalog', {'op': 'catalog'}, {})
        listed = next(row for row in catalog['events'] if row['ref'] == event['ref'])
        self.assertEqual(listed['available'], 5)
        self.assertEqual([tier['available'] for tier in listed['tiers']], [5, 4])
