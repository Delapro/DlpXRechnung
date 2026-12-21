"""Black-box CLI tests. No third-party Python packages; fixture data is synthetic."""
import argparse
import copy
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import xml.etree.ElementTree as ET
from decimal import Decimal


def run_tests(options):
    binary = Path(options.binary).resolve(strict=True)
    results = Path(options.results).resolve()
    results.mkdir(parents=True, exist_ok=True)
    # Never recursively delete an arbitrary user-specified output directory.
    if (results / 'manifest.json').exists():
        (results / 'manifest.json').unlink()
    fixture = Path(__file__).with_name('sample.transfer.xml')
    baseline = ET.parse(fixture).getroot()
    manifest = []
    with tempfile.TemporaryDirectory(prefix='DlpXRechnung test ') as folder:
        work = Path(folder)
        if options.framework == 'net48':
            target = work / 'DlpXRechnung.exe'
            shutil.copyfile(binary, target)
            command = [str(target)]  # deliberately no DLL or app.config next to it
        else:
            command = ['dotnet', str(binary)]
        shutil.copyfile(fixture, work / 'sample.transfer.xml')

        def cli(expected, *args):
            result = subprocess.run(command + list(map(str, args)), cwd=work,
                                    capture_output=True, timeout=60)
            stdout = result.stdout.decode('utf-8-sig', errors='strict')
            stderr = result.stderr.decode('utf-8-sig', errors='strict')
            assert result.returncode == expected, (args, expected, result.returncode, stdout, stderr)
            return stdout, stderr

        def variant(name, changes, encoding='utf-8'):
            doc = copy.deepcopy(baseline)
            for path, value in changes.items():
                parent_path, field = path.rsplit('/', 1)
                parent = doc.find(parent_path)
                assert parent is not None, path
                element = parent.find(field)
                if element is None:
                    element = ET.SubElement(parent, field)
                element.text = value
            file = work / (name + '.transfer.xml')
            ET.ElementTree(doc).write(file, encoding=encoding, xml_declaration=True)
            return file

        def emit(name, source, validator='mustang', profile='EN16931', extra=(), gross='107', kind='380'):
            dest = work / (name + '.xml')
            cli(0, source, dest, *extra)
            raw = dest.read_bytes()
            raw.decode('utf-8-sig', errors='strict')
            doc = ET.fromstring(raw)
            assert doc.tag == '{urn:un:unece:uncefact:data:standard:CrossIndustryInvoice:100}CrossIndustryInvoice'
            text = ''.join(doc.itertext())
            assert 'Musterstraße' in text and 'Prüfung' in text and 'Schwäbisch' in text
            assert not any(s in text for s in ('FIKTIVER PATIENT', 'FIKTIVER BEHANDLER', 'DE001234'))
            guid = doc.find('.//{*}GuidelineSpecifiedDocumentContextParameter/{*}ID').text.lower()
            if profile == 'XRECHNUNG':
                assert 'xrechnung_3.0' in guid
                if Decimal(gross) > 0:
                    assert '#SKONTO#' in text
            elif profile == 'EXTENDED':
                assert 'extended' in guid
            else:
                assert 'en16931' in guid and 'extended' not in guid and 'xrechnung' not in guid
            assert doc.find('./{*}ExchangedDocument/{*}TypeCode').text == kind
            header = doc.find('.//{*}SpecifiedTradeSettlementHeaderMonetarySummation')
            assert Decimal(header.find('{*}GrandTotalAmount').text) == Decimal(gross)
            shutil.copyfile(dest, results / dest.name)
            manifest.append({'file': dest.name, 'validator': validator, 'profile': profile})
            return dest

        help_text, _ = cli(0)
        assert '--help' in help_text and '--log-file' in help_text
        assert cli(0, '--help')[0] == help_text == cli(0, '-h')[0]
        assert options.version in cli(0, '--version')[0]
        assert 'Apache License' in cli(0, '--licenses')[0]
        cli(2, '--no-such-option')
        cli(2, '--debug')
        cli(2, '--quiet', '--verbose', 'sample.transfer.xml', 'bad.xml')
        cli(2, 'sample.transfer.xml', 'bad.xml', '--log-file')
        cli(2, 'sample.transfer.xml', 'bad.pdf')
        cli(2, 'sample.transfer.xml', 'sample.transfer.xml')
        cli(2, 'sample.transfer.xml', 'bad.xml', '--log-file', 'sample.transfer.xml')
        cli(2, 'sample.transfer.xml', 'bad.xml', '--log-file', 'PrnDrv.LOG')
        cli(4, 'missing.xml', 'bad.xml')
        (work / 'malformed.xml').write_text('<broken>', encoding='utf-8')
        cli(3, 'malformed.xml', 'bad.xml')
        (work / 'xxe.xml').write_text('<!DOCTYPE x [<!ENTITY xxe SYSTEM "file:///etc/passwd">]><x>&xxe;</x>', encoding='utf-8')
        cli(3, 'xxe.xml', 'bad.xml')
        sample = emit('sample', work / 'sample.transfer.xml', extra=('--debug',))
        log = (work / 'DlpXRechnung.log').read_bytes()
        assert not log.startswith(b'\xef\xbb\xbf'), 'UTF-8 log contains a BOM'
        log_text = log.decode('utf-8', errors='strict')
        assert 'Plausibilitätsprüfung' in log_text, 'Expected UTF-8 success message missing from log'
        assert 'FIKTIVER' not in log_text
        assert not (work / 'PrnDrv.LOG').exists()
        cli(0, 'sample.transfer.xml', 'sample.xml', '--quiet')
        assert cli(0, 'sample.transfer.xml', 'quiet.xml', '--quiet')[0] == ''
        cli(0, '--verbose', '--log-file', 'custom log.txt', '--', 'sample.transfer.xml', 'verbose.xml')
        assert (work / 'custom log.txt').stat().st_size
        emit('utf8', variant('utf8', {}))
        emit('extended', variant('extended', {'ExportSettings/Profile': 'EXTENDED'}), profile='EXTENDED')
        emit('legacy20', variant('legacy20', {'ExportSettings/Version': '2.0'}))
        xr = {'ExportSettings/Format': 'XRECHNUNG', 'ExportSettings/Profile': 'AUTO'}
        emit('xr', variant('xr', xr), validator='kosit', profile='XRECHNUNG')
        emit('hybrid_xr', variant('hybrid_xr', {'ExportSettings/Profile': 'XRECHNUNG'}), validator='kosit', profile='XRECHNUNG')
        emit('zero', variant('zero', {'Taxes/VatRate': '0', 'Taxes/TaxAmount': '0', 'Totals/TaxAmount': '0', 'Totals/GrossAmount': '100', 'Lines/Line/VatRate': '0', 'Taxes/TaxCategory': 'Z'}), gross='100')
        emit('correction', variant('correction', {'Head/DocumentType': '384', 'Head/OriginalInvoiceNo': 'TEST-2026-000', 'Head/OriginalInvoiceDate': '2026-12-01'}), kind='384')
        emit('credit', variant('credit', {'Head/DocumentType': '381', 'Head/OriginalInvoiceNo': 'TEST-2026-000', 'Head/OriginalInvoiceDate': '2026-12-01'}), kind='381')
        emit('rounding', variant('rounding', {'Lines/Line/Quantity': '3', 'Lines/Line/UnitPrice': '33.3333'}))
        emit('split_discount', variant('split_discount', {'Payment/SkontoMat': '1', 'Payment/SkontoBasisLeis': '80', 'Payment/SkontoBasisMat': '27'}))
        for name, changes in {
            'peppol': {'ExportSettings/ValidationRules': 'PEPPOL'},
            'unsupported': {'ExportSettings/Version': '2.6'},
            'badtotal': {'Totals/GrossAmount': '108'},
            'discount': {'Payment/SkontoMat': '1'},
            'no-reference': {'Head/DocumentType': '384'},
            'no-tax-category': {'Taxes/VatRate': '0', 'Taxes/TaxAmount': '0', 'Totals/TaxAmount': '0', 'Totals/GrossAmount': '100', 'Lines/Line/VatRate': '0'},
        }.items():
            before = sample.read_bytes()
            cli(3, variant(name, changes), sample)
            assert sample.read_bytes() == before, 'Existing target changed on failure'
        assert not (work / 'bad.xml').exists()
        assert not list(work.glob('*.pdf')) and not list(work.glob('*.ZUGFERD.OK'))
        assert not list(work.glob('.dlpx-*'))
        if options.framework == 'net48':
            assert not list(work.glob('*.dll')) and not list(work.glob('*.exe.config'))
    (results / 'manifest.json').write_text(json.dumps(manifest, indent=2), encoding='utf-8')
    print(f'{options.framework}: {len(manifest)} invoices and negative/CLI tests passed')


if __name__ == '__main__':
    p = argparse.ArgumentParser()
    p.add_argument('--framework', required=True, choices=['net48', 'net11.0'])
    p.add_argument('--binary', required=True)
    p.add_argument('--results', required=True)
    p.add_argument('--version', required=True)
    run_tests(p.parse_args())
