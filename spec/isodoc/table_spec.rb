require "spec_helper"

RSpec.describe IsoDoc::Bipm do
  it "processes table" do
    mock_uuid_increment
    input = <<~INPUT
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm">
        <sections>
          <clause id="A">
           <table id="tableD-1" alt="tool tip" summary="long desc" width="70%" keep-with-next="true" keep-lines-together="true">
          <name>Repeatability and reproducibility of <em>husked</em> rice yield<fn reference="1"><p>X</p></fn></name>
          <colgroup>
          <col width="30%"/>
          <col width="20%"/>
          <col width="20%"/>
          <col width="20%"/>
          <col width="10%"/>
          </colgroup>
          <thead>
            <tr>
              <td rowspan="2" align="left">Description</td>
              <td colspan="4" align="center">Rice sample</td>
            </tr>
            <tr>
              <td valign="top" align="left">Arborio</td>
              <td valign="middle" align="center">Drago<fn reference="a">
          <p id="_0fe65e9a-5531-408e-8295-eeff35f41a55">Parboiled rice.</p>
        </fn></td>
              <td valign="bottom" align="center">Balilla<fn reference="a">
          <p id="_0fe65e9a-5531-408e-8295-eeff35f41a55">Parboiled rice.</p>
        </fn></td>
              <td align="center">Thaibonnet</td>
            </tr>
            </thead>
            <tbody>
            <tr>
              <th align="left">Number of laboratories retained after eliminating outliers</th>
              <td align="center">13</td>
              <td align="center">11</td>
              <td align="center">13</td>
              <td align="center">13</td>
            </tr>
            <tr>
              <td align="left">Mean value, g/100 g</td>
              <td align="center">81,2</td>
              <td align="center">82,0</td>
              <td align="center">81,8</td>
              <td align="center">77,7</td>
            </tr>
            </tbody>
            <tfoot>
            <tr>
              <td align="left">Reproducibility limit, <stem type="AsciiMath">R</stem> (= 2,83 <stem type="AsciiMath">s_R</stem>)</td>
              <td align="center">2,89</td>
              <td align="center">0,57</td>
              <td align="center">2,26</td>
              <td align="center">
              <key>
                <dl><dt>6,06</dt><dd>Definition</dd></dl>
              </key>
            </td>
            </tr>
          </tfoot>
          <key>
             <name>Key</name>
          <dt>Drago</dt>
        <dd>A type of rice</dd>
        </dl>
          </key>
              <source status="generalisation">
          <origin bibitemid="ISO712" type="inline" citeas="">
            <localityStack>
              <locality type="section">
                <referenceFrom>1</referenceFrom>
              </locality>
            </localityStack>
          </origin>
          <modification>
            <p id="_">with adjustments</p>
          </modification>
        </source>
              <source status="specialisation">
          <origin bibitemid="ISO712" type="inline" citeas="">
            <localityStack>
              <locality type="section">
                <referenceFrom>2</referenceFrom>
              </locality>
            </localityStack>
          </origin>
        </source>
        <note><p>This is a table about rice</p></note>
        </table>
            <table id="C" unnumbered="true">
              <name>Second Table</name>
            </table>
            <quote>
            <table id="D">
              <name>Second Table<fn reference="1a"><p>X1</p></fn></name>
              <tbody>
              <tr><td>Text<fn reference="2a"><p>Y</p></fn></td></tr>
              </tbody>
            </table>
            <table id="D1">
              <name>Second Table<fn reference="1a"><p>X11</p></fn></name>
              <tbody>
              <tr><td>Text<fn reference="2a"><p>Y1</p></fn></td></tr>
              </tbody>
            </table>
            </quote>
          </clause>
        </sections>
      </bipm-standard>
    INPUT

    presxml = <<~INPUT
      <?xml version="1.0"?>
      <bipm-standard xmlns="https://open.ribose.com/standards/bipm" type="presentation">
        <preface><clause type="toc" id="_" displayorder="1"><fmt-title depth="1" id="_">Contents</fmt-title></clause>
       </preface><sections>
          <clause id="A" displayorder="2"><fmt-title depth="1" id="_"><span class="fmt-caption-label"><semx element="autonum" source="A">1</semx><span class="fmt-clause-delim">.</span></span></fmt-title><fmt-xref-label><span class="fmt-element-name">Chapter</span> <semx element="autonum" source="A">1</semx></fmt-xref-label>
           <table id="tableD-1" alt="tool tip" summary="long desc" width="70%" keep-with-next="true" keep-lines-together="true" autonum="1">
          <name id="_">Repeatability and reproducibility of <em>husked</em> rice yield<fn reference="1" original-id="_" original-reference="1" id="_" target="_"><p>X</p><fmt-fn-label><span class="fmt-caption-label"><sup><span class="fmt-label-delim">(</span><semx element="autonum" source="_">1</semx><span class="fmt-label-delim">)</span></sup></span></fmt-fn-label></fn></name><fmt-name id="_"><span class="fmt-caption-label"><span class="fmt-element-name">Table</span> <semx element="autonum" source="tableD-1">1</semx></span><span class="fmt-caption-delim">.<tab/></span><semx element="name" source="_">Repeatability and reproducibility of <em>husked</em> rice yield<fn reference="1" id="_" original-reference="1" target="_"><p>X</p><fmt-fn-label><span class="fmt-caption-label"><sup><span class="fmt-label-delim">(</span><semx element="autonum" source="_">1</semx><span class="fmt-label-delim">)</span></sup></span></fmt-fn-label></fn></semx></fmt-name><fmt-xref-label><span class="fmt-element-name">Table</span> <semx element="autonum" source="tableD-1">1</semx></fmt-xref-label>
          <colgroup>
          <col width="30%"/>
          <col width="20%"/>
          <col width="20%"/>
          <col width="20%"/>
          <col width="10%"/>
          </colgroup>
          <thead>
            <tr>
              <td rowspan="2" align="left">Description</td>
              <td colspan="4" align="center">Rice sample</td>
            </tr>
            <tr>
              <td valign="top" align="left">Arborio</td>
              <td valign="middle" align="center">Drago<fn reference="a" id="_" target="_">
          <p original-id="_">Parboiled rice.</p>
        <fmt-fn-label><span class="fmt-caption-label"><sup><span class="fmt-label-delim">(</span><semx element="autonum" source="_">a</semx><span class="fmt-label-delim">)</span></sup></span></fmt-fn-label></fn></td>
              <td valign="bottom" align="center">Balilla<fn reference="a" id="_" target="_">
          <p id="_">Parboiled rice.</p>
        <fmt-fn-label><span class="fmt-caption-label"><sup><span class="fmt-label-delim">(</span><semx element="autonum" source="_">a</semx><span class="fmt-label-delim">)</span></sup></span></fmt-fn-label></fn></td>
              <td align="center">Thaibonnet</td>
            </tr>
            </thead>
            <tbody>
            <tr>
              <th align="left">Number of laboratories retained after eliminating outliers</th>
              <td align="center">13</td>
              <td align="center">11</td>
              <td align="center">13</td>
              <td align="center">13</td>
            </tr>
            <tr>
              <td align="left">Mean value, g/100 g</td>
              <td align="center">81,2</td>
              <td align="center">82,0</td>
              <td align="center">81,8</td>
              <td align="center">77,7</td>
            </tr>
            </tbody>
            <tfoot>
            <tr>
              <td align="left">Reproducibility limit, <stem type="AsciiMath" id="_">R</stem><fmt-stem type="AsciiMath"><semx element="stem" source="_">R</semx></fmt-stem> (= 2,83 <stem type="AsciiMath" id="_">s_R</stem><fmt-stem type="AsciiMath"><semx element="stem" source="_">s_R</semx></fmt-stem>)</td>
              <td align="center">2,89</td>
              <td align="center">0,57</td>
              <td align="center">2,26</td>
              <td align="center">
              <key>
                <dl><dt>6,06</dt><dd>Definition</dd></dl>
              </key>
            </td>
            </tr>
          </tfoot>
          <key>
             <name>Key</name>
          <dt>Drago</dt>
        <dd>A type of rice</dd>
        </key>
          <fmt-footnote-container><fmt-fn-body id="_" target="_" reference="a"><semx element="fn" source="_">
          <p id="_"><fmt-fn-label><span class="fmt-caption-label"><sup><span class="fmt-label-delim">(</span><semx element="autonum" source="_">a</semx><span class="fmt-label-delim">)</span></sup></span><span class="fmt-caption-delim"><tab/></span></fmt-fn-label>Parboiled rice.</p>
        </semx></fmt-fn-body></fmt-footnote-container></table>
              <source status="generalisation" id="_">
          <origin bibitemid="ISO712" type="inline" citeas="">
            <localityStack>
              <locality type="section">
                <referenceFrom>1</referenceFrom>
              </locality>
            </localityStack>
          </origin>
          <modification id="_">
            <p id="_">with adjustments</p>
          </modification>
        </source><fmt-source><semx element="source" source="_">
          <origin bibitemid="ISO712" type="inline" citeas="" id="_">
            <localityStack>
              <locality type="section">
                <referenceFrom>1</referenceFrom>
              </locality>
            </localityStack>
          </origin><semx element="origin" source="_"><fmt-origin bibitemid="ISO712" type="inline" citeas=""><localityStack>
              <locality type="section">
                <referenceFrom>1</referenceFrom>
              </locality>
            </localityStack>,  Section 1</fmt-origin></semx>
           &#x2014; <semx element="modification" source="_">with adjustments</semx>
        </semx></fmt-source>
              <source status="specialisation" id="_">
          <origin bibitemid="ISO712" type="inline" citeas="">
            <localityStack>
              <locality type="section">
                <referenceFrom>2</referenceFrom>
              </locality>
            </localityStack>
          </origin>
        </source><fmt-source><semx element="source" source="_">
          <origin bibitemid="ISO712" type="inline" citeas="" id="_">
            <localityStack>
              <locality type="section">
                <referenceFrom>2</referenceFrom>
              </locality>
            </localityStack>
          </origin><semx element="origin" source="_"><fmt-origin bibitemid="ISO712" type="inline" citeas=""><localityStack>
              <locality type="section">
                <referenceFrom>2</referenceFrom>
              </locality>
            </localityStack>,  Section 2</fmt-origin></semx>
        </semx></fmt-source>
        <note><fmt-name id="_"><span class="fmt-caption-label">Note</span><span class="fmt-label-delim">:<tab/></span></fmt-name><p>This is a table about rice</p></note>
        <fmt-footnote-container><fmt-fn-body id="_" target="" reference="1"><semx element="fn" source="_"><p><fmt-fn-label><span class="fmt-caption-label"><sup><span class="fmt-label-delim">(</span><semx element="autonum" source="_">1</semx><span class="fmt-label-delim">)</span></sup></span><span class="fmt-caption-delim"><tab/></span></fmt-fn-label>X</p></semx></fmt-fn-body></fmt-footnote-container></clause>
            <table id="C" unnumbered="true">
              <name id="_">Second Table</name><fmt-name id="_"><span class="fmt-caption-label"><span class="fmt-element-name">Table</span></span><span class="fmt-caption-delim">.<tab/></span><semx element="name" source="_">Second Table</semx></fmt-name>
            </table>
            <quote>
            <table id="D">
              <name id="_">Second Table<fn reference="1a" original-id="_"><p>X1</p></fn></name><fmt-name id="_"><span class="fmt-caption-label"><span class="fmt-element-name">Table</span></span><span class="fmt-caption-delim">.<tab/></span><semx element="name" source="_">Second Table<fn reference="1a" id="_"><p>X1</p></fn></semx></fmt-name>
              <tbody>
              <tr><td>Text<fn reference="2a" id="_"><p>Y</p></fn></td></tr>
              </tbody>
            </table>
            <table id="D1">
              <name id="_">Second Table<fn reference="1a" original-id="_"><p>X11</p></fn></name><fmt-name id="_"><span class="fmt-caption-label"><span class="fmt-element-name">Table</span></span><span class="fmt-caption-delim">.<tab/></span><semx element="name" source="_">Second Table<fn reference="1a" id="_"><p>X11</p></fn></semx></fmt-name>
              <tbody>
              <tr><td>Text<fn reference="2a" id="_"><p>Y1</p></fn></td></tr>
              </tbody>
            </table>
            </quote>
          </sections>
        </bipm-standard>
    INPUT

    pres_output =
      IsoDoc::Bipm::PresentationXMLConvert
        .new(presxml_options)
        .convert("test", input, true)
    expect(strip_guid(pres_output
      .gsub(%r{<localized-strings>.*</localized-strings>}m, "")))
      .to(be_xml_equivalent_to(presxml))
  end
end
