/// Calendar exposure and shippable stock in the official snapshot / 官方快照批次效期与可发库存。
Class BasketRescue.WarehouseCube Extends %DeepSee.CubeDefinition [ DependsOn = BasketRescue.BILabels ]
{

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube name="BasketRescueWarehouse" sourceClass="SC.Data.ProductInventory" defaultListing="Lots"
      buildRestriction="uid IN (SELECT LotUID FROM BasketRescue.OfficialLot)">
  <dimension name="ShelfLife">
    <hierarchy name="H1">
      <level name="Window" sourceExpression="%cube.Window(%source.expirationDate)"/>
      <level name="SKU" sourceProperty="productId"/>
      <level name="Lot" sourceProperty="uid"/>
    </hierarchy>
  </dimension>
  <dimension name="Shipping"><hierarchy name="H1">
    <level name="Disposition" sourceExpression="%cube.Disposition(%source.expirationDate,%source.quantity,%source.quantityReserved,%source.quantityUom,%source.quantityReservedUom)"/>
  </hierarchy></dimension>
  <!-- 原始分组键和 SKU 不变；中文层级通过 isName 属性给成员显示中文名称。 -->
  <dimension name="ShelfLifeZH" displayName="库存效期"><hierarchy name="H1">
    <level name="Window" displayName="效期区间" sourceExpression="%cube.Window(%source.expirationDate)">
      <property name="Label" isName="true" sourceExpression="%cube.WindowLabel(%source.expirationDate)"/>
    </level>
    <level name="SKU" displayName="物料编号" sourceProperty="productId"/>
    <level name="Lot" displayName="批次编号" sourceProperty="uid"/>
  </hierarchy></dimension>
  <measure name="OnHand" displayName="On hand (Each)" sourceProperty="quantity" aggregate="SUM"/>
  <measure name="Shippable" displayName="Shippable (Each)" sourceExpression="%cube.Shippable(%source.expirationDate,%source.quantity,%source.quantityReserved,%source.quantityUom,%source.quantityReservedUom)" aggregate="SUM"/>
  <calculatedMember dimension="Measures" name="Share" displayName="Share of official lots"
    valueExpression='[Measures].[%COUNT] / %MDX("SELECT [Measures].[%COUNT] ON 0 FROM BasketRescueWarehouse")' formatString="0.00%"/>
  <listing name="Lots" listingType="table" fieldList="uid,productId,siteLocationId,expirationDate,quantity,quantityUom,quantityReserved,quantityReservedUom,(BasketRescue.CrunchCoLots_ShippingReason(source.expirationDate,source.quantity,source.quantityReserved,source.quantityUom,source.quantityReservedUom)) AS Disposition"/>
  <!-- 中文明细沿用相同的源字段，同时翻译单位和可发状态。 -->
  <listing name="LotsZH" displayName="批次明细" listingType="table" fieldList="uid AS 批次编号,productId AS 物料编号,siteLocationId AS 库位编号,expirationDate AS 到期时间,quantity AS 在库数量,(BasketRescue.BILabels_Chinese(source.quantityUom)) AS 库存单位,quantityReserved AS 已预留数量,(BasketRescue.BILabels_Chinese(source.quantityReservedUom)) AS 预留单位,(BasketRescue.BILabels_Chinese(BasketRescue.CrunchCoLots_ShippingReason(source.expirationDate,source.quantity,source.quantityReserved,source.quantityUom,source.quantityReservedUom))) AS 可发状态"/>
</cube>
}

/// Use neutral quantities to classify dates independently of stock / 使用中性数量，让零库存批次仍归入正确的效期区间。
ClassMethod Window(expiry As %String) As %String
{
    set reason=##class(BasketRescue.CrunchCoLots).Eligibility(expiry,##class(BasketRescue.CrunchCoLots).#SnapshotDate,1,0,"Each","",.unused)
    quit $select(reason="":"long-life",1:reason)
}

/// 根据原始效期分类返回展示名，保持中文、英文层级的成员主键一致。
ClassMethod WindowLabel(expiry As %String) As %String
{
    quit ##class(BasketRescue.BILabels).Chinese(..Window(expiry))
}

/// Return the same first blocking reason as the picker / 与拣货查询共用排除原因和业务时钟。
ClassMethod Disposition(expiry As %String, quantity As %Numeric, reserved As %Numeric, unit As %String, reservedUnit As %String) As %String
{
    quit ##class(BasketRescue.CrunchCoLots).ShippingReason(expiry,quantity,reserved,unit,reservedUnit)
}

/// Count units only after date and reservation checks / 通过日期和预留校验后才计入可发货数量。
ClassMethod Shippable(expiry As %String, quantity As %Numeric, reserved As %Numeric, unit As %String, reservedUnit As %String) As %Numeric
{
    set reason=##class(BasketRescue.CrunchCoLots).Eligibility(expiry,##class(BasketRescue.CrunchCoLots).#SnapshotDate,quantity,reserved,unit,reservedUnit,.available)
    quit $select(reason="":available,1:0)
}
}
